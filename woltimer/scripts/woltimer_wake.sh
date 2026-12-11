#!/bin/sh
# 定时唤醒执行脚本：由 cru 定时任务或手动测试调用
# 用法:
#   woltimer_wake.sh rule <rule_index>
#   woltimer_wake.sh manual <MAC> [IFACE] [NAME_B64]

export PATH=/koolshare/bin:/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin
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

    # 清理首尾空白，避免无效接口名或 MAC
    mac=$(echo "${mac}" | tr -d ' \t\r\n')
    iface=$(echo "${iface}" | tr -d ' \t\r\n')
    [ -z "${iface}" ] && iface=$(dbus get woltimer_iface | tr -d ' \t\r\n')
    [ -z "${iface}" ] && iface="br0"
    [ -z "${name}" ] && name="未命名设备"

    if ! is_valid_mac "${mac}"; then
        log_msg "[${trigger}] 失败：设备「${name}」MAC 地址格式无效 (${mac})"
        return 1
    fi

    local err_msg=""
    local tried=""

    # 1. 优先尝试 ether-wake（兼容绝对路径与 PATH）
    local ew_bin=""
    for p in ether-wake /usr/sbin/ether-wake /usr/bin/ether-wake /sbin/ether-wake /opt/sbin/ether-wake /opt/bin/ether-wake; do
        if command -v "${p}" >/dev/null 2>&1; then
            ew_bin=$(command -v "${p}")
            break
        elif [ -x "${p}" ]; then
            ew_bin="${p}"
            break
        fi
    done

    if [ -n "${ew_bin}" ]; then
        tried="${tried} ${ew_bin}"
        err_msg=$("${ew_bin}" -b -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (${ew_bin} -b)"
            return 0
        }
        err_msg=$("${ew_bin}" -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (${ew_bin})"
            return 0
        }
        err_msg=$("${ew_bin}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 发送唤醒包 (${ew_bin})"
            return 0
        }
    fi

    # 2. 尝试无连字符的 etherwake（部分固件/Entware 命名）
    local ew2_bin=""
    for p in etherwake /usr/sbin/etherwake /usr/bin/etherwake /opt/bin/etherwake /opt/sbin/etherwake; do
        if command -v "${p}" >/dev/null 2>&1; then
            ew2_bin=$(command -v "${p}")
            break
        elif [ -x "${p}" ]; then
            ew2_bin="${p}"
            break
        fi
    done

    if [ -n "${ew2_bin}" ]; then
        tried="${tried} ${ew2_bin}"
        err_msg=$("${ew2_bin}" -b -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (${ew2_bin})"
            return 0
        }
        err_msg=$("${ew2_bin}" -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (${ew2_bin})"
            return 0
        }
    fi

    # 3. 尝试 BusyBox 内置 ether-wake 小程序
    if command -v busybox >/dev/null 2>&1 && busybox --list 2>/dev/null | grep -qx 'ether-wake'; then
        tried="${tried} busybox:ether-wake"
        err_msg=$(busybox ether-wake -b -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (busybox ether-wake)"
            return 0
        }
        err_msg=$(busybox ether-wake -i "${iface}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${iface} 发送唤醒包 (busybox ether-wake)"
            return 0
        }
    fi

    # 4. 尝试 wol / wakelan
    local bcast
    bcast=$(get_broadcast_ip "${iface}")

    if command -v wol >/dev/null 2>&1; then
        tried="${tried} wol"
        err_msg=$(wol -i "${bcast}" "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast} 发送唤醒包 (wol)"
            return 0
        }
        err_msg=$(wol "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 发送唤醒包 (wol)"
            return 0
        }
    fi

    if command -v wakelan >/dev/null 2>&1; then
        tried="${tried} wakelan"
        err_msg=$(wakelan -b "${bcast}" -m "${mac}" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast} 发送唤醒包 (wakelan)"
            return 0
        }
    fi

    # 5. 兜底方案：纯 Shell 构造 102 字节 UDP 魔术包，通过 socat / nc / busybox nc 发送
    if command -v socat >/dev/null 2>&1; then
        tried="${tried} socat"
        err_msg=$(build_magic_packet "${mac}" | socat - "UDP-DATAGRAM:${bcast}:9,broadcast" 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast}:9 发送唤醒包 (socat)"
            return 0
        }
    fi

    if command -v nc >/dev/null 2>&1; then
        tried="${tried} nc"
        err_msg=$(build_magic_packet "${mac}" | nc -u -w 1 "${bcast}" 9 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast}:9 发送唤醒包 (nc)"
            return 0
        }
    fi

    if command -v busybox >/dev/null 2>&1 && busybox --list 2>/dev/null | grep -qx 'nc'; then
        tried="${tried} busybox:nc"
        err_msg=$(build_magic_packet "${mac}" | busybox nc -u -w 1 "${bcast}" 9 2>&1) && {
            log_msg "[${trigger}] 成功：已向「${name}」(${mac}) 通过 ${bcast}:9 发送唤醒包 (busybox nc)"
            return 0
        }
    fi

    # 输出详细诊断信息，方便定位固件实际工具
    local clean_err
    clean_err=$(echo "${err_msg}" | tr '\r\n' ' ' | cut -c 1-160)
    if [ -n "${tried}" ]; then
        log_msg "[${trigger}] 失败：已尝试${tried} (接口=${iface}, 广播=${bcast})，错误：${clean_err:-未知错误}"
    else
        local found_bins
        found_bins=$(find /bin /sbin /usr/bin /usr/sbin /koolshare/bin -name '*wake*' -o -name '*wol*' 2>/dev/null | tr '\n' ' ')
        log_msg "[${trigger}] 失败：未找到唤醒工具 (接口=${iface})，固件内相关文件：${found_bins:-无}"
    fi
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
