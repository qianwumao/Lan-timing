#!/bin/sh
# 定时唤醒执行脚本：由 cru 定时任务或手动测试调用
# 用法:
#   woltimer_wake.sh rule <rule_index>
#   woltimer_wake.sh manual <MAC> [IFACE] [NAME_B64]

export PATH=/koolshare/bin:/opt/sbin:/opt/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
source /koolshare/scripts/base.sh

LOG_FILE="/tmp/woltimer.log"
MAX_LOG_LINES=200

log_msg() {
    local ts
    ts=$(TZ=UTC-8 date "+%Y-%m-%d %H:%M:%S")
    echo "[${ts}] $1" >> "${LOG_FILE}"
    # 限制日志行数，防止占用过多内存
    if [ -f "${LOG_FILE}" ]; then
        local lines
        lines=$(wc -l < "${LOG_FILE}" 2>/dev/null || echo 0)
        if [ "${lines}" -gt "${MAX_LOG_LINES}" ]; then
            tail -n "${MAX_LOG_LINES}" "${LOG_FILE}" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "${LOG_FILE}"
        fi
    fi
}

is_valid_mac() {
    echo "$1" | grep -Eq '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$'
}

get_broadcast_ip() {
    local iface="$1"
    local bcast=""
    bcast=$(ifconfig "${iface}" 2>/dev/null | sed -n 's/.*Bcast:\([0-9.]*\).*/\1/p' | head -n 1)
    if [ -z "${bcast}" ]; then
        bcast=$(ip -4 addr show dev "${iface}" 2>/dev/null | sed -n 's/.*brd \([0-9.]*\).*/\1/p' | head -n 1)
    fi
    [ -z "${bcast}" ] && bcast="255.255.255.255"
    echo "${bcast}"
}

build_magic_packet() {
    # 构造标准 102 字节 WOL 魔术包（6 x 0xFF + 16 x MAC），使用 POSIX 八进制转义兼容所有 BusyBox
    local mac_oct
    mac_oct=$(echo "$1" | awk -F: '
        BEGIN { h = "0123456789ABCDEF" }
        {
            out = ""
            for (i = 1; i <= 6; i++) {
                s = toupper($i)
                v = (index(h, substr(s, 1, 1)) - 1) * 16 + (index(h, substr(s, 2, 1)) - 1)
                out = out sprintf("\\%03o", v)
            }
            print out
        }
    ')
    printf '\377\377\377\377\377\377'
    local i=0
    while [ "${i}" -lt 16 ]; do
        printf "${mac_oct}"
        i=$((i + 1))
    done
}

send_wol() {
    local mac="$1"
    local iface="$2"
    local name="$3"
    local trigger="$4"

    [ -z "${iface}" ] && iface=$(dbus get woltimer_iface)
    [ -z "${iface}" ] && iface="br0"
    [ -z "${name}" ] && name="未命名设备"

    if ! is_valid_mac "${mac}"; then
        log_msg "[${trigger}] 失败：设备「${name}」MAC 地址格式无效 (${mac})"
        return 1
    fi

    # 1. 优先使用系统自带 ether-wake
    if command -v ether-wake >/dev/null 2>&1; then
        if ether-wake -b -i "${iface}" "${mac}" >/dev/null 2>&1 || ether-wake -i "${iface}" "${mac}" >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (ether-wake)"
            return 0
        fi
    fi

    # 2. 尝试 BusyBox 内置 ether-wake 小程序（部分固件未创建独立软链接）
    if command -v busybox >/dev/null 2>&1 && busybox --list 2>/dev/null | grep -qx 'ether-wake'; then
        if busybox ether-wake -b -i "${iface}" "${mac}" >/dev/null 2>&1 || busybox ether-wake -i "${iface}" "${mac}" >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (busybox ether-wake)"
            return 0
        fi
    fi

    # 3. 尝试系统自带或 Entware 的 wol / wakelan 工具
    local bcast
    bcast=$(get_broadcast_ip "${iface}")

    if command -v wol >/dev/null 2>&1; then
        if wol -i "${bcast}" "${mac}" >/dev/null 2>&1 || wol "${mac}" >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast} 发送唤醒包 (wol)"
            return 0
        fi
    fi

    if command -v wakelan >/dev/null 2>&1; then
        if wakelan -b "${bcast}" -m "${mac}" >/dev/null 2>&1 || wakelan -m "${mac}" >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast} 发送唤醒包 (wakelan)"
            return 0
        fi
    fi

    # 4. 兜底方案：纯 Shell 构造 102 字节 UDP 魔术包，通过 socat 或 nc 发送至局域网广播地址:9
    if command -v socat >/dev/null 2>&1; then
        if build_magic_packet "${mac}" | socat - "UDP-DATAGRAM:${bcast}:9,broadcast" >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast}:9 发送唤醒包 (socat)"
            return 0
        fi
    fi

    if command -v nc >/dev/null 2>&1; then
        if build_magic_packet "${mac}" | nc -u -w 1 "${bcast}" 9 >/dev/null 2>&1; then
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast}:9 发送唤醒包 (nc)"
            return 0
        fi
    fi

    log_msg "[${trigger}] 失败：路由器未找到可用的唤醒工具 (ether-wake / busybox ether-wake / wol / socat / nc)"
    return 1
}

MODE="$1"
case "${MODE}" in
rule)
    RULE_IDX="$2"
    RULES_B64=$(dbus get woltimer_rules_b64)
    if [ -z "${RULES_B64}" ] || [ -z "${RULE_IDX}" ]; then
        log_msg "[定时] 跳过：规则列表为空或索引无效"
        exit 1
    fi
    # 提取第 RULE_IDX 行（格式: enable|name|mac|hour|min|week|iface）
    LINE=$(echo "${RULES_B64}" | base64 -d 2>/dev/null | sed -n "${RULE_IDX}p")
    if [ -z "${LINE}" ]; then
        log_msg "[定时] 跳过：未找到第 ${RULE_IDX} 条规则"
        exit 1
    fi
    R_ENABLE=$(echo "${LINE}" | awk -F'|' '{print $1}')
    R_NAME=$(echo "${LINE}" | awk -F'|' '{print $2}')
    R_MAC=$(echo "${LINE}" | awk -F'|' '{print $3}')
    R_IFACE=$(echo "${LINE}" | awk -F'|' '{print $7}')

    if [ "${R_ENABLE}" != "1" ]; then
        exit 0
    fi
    send_wol "${R_MAC}" "${R_IFACE}" "${R_NAME}" "定时"
    ;;
manual)
    MAC="$2"
    IFACE="$3"
    NAME_B64="$4"
    NAME=""
    if [ -n "${NAME_B64}" ]; then
        NAME=$(echo "${NAME_B64}" | base64 -d 2>/dev/null)
    fi
    send_wol "${MAC}" "${IFACE}" "${NAME}" "手动"
    ;;
*)
    echo "Usage: $0 {rule <index>|manual <MAC> [IFACE] [NAME_B64]}"
    exit 1
    ;;
esac
