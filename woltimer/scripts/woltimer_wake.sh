#!/bin/sh
# 定时唤醒执行脚本：由 cru 定时任务或手动测试调用
# 用法:
#   woltimer_wake.sh rule <rule_index>
#   woltimer_wake.sh manual <MAC> [IFACE] [NAME_B64]

export PATH=/koolshare/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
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

    if ! command -v ether-wake >/dev/null 2>&1; then
        log_msg "[${trigger}] 失败：路由器未找到 ether-wake 命令"
        return 1
    fi

    # 优先广播模式发送魔术包，不兼容时回退普通模式
    if ether-wake -b -i "${iface}" "${mac}" >/dev/null 2>&1; then
        log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包"
        return 0
    elif ether-wake -i "${iface}" "${mac}" >/dev/null 2>&1; then
        log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包"
        return 0
    else
        log_msg "[${trigger}] 失败：向「${name}」(${mac}) 通过 ${iface} 发送唤醒包出错"
        return 1
    fi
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
