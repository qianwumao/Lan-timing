#!/bin/sh
# 定时唤醒主控脚本：处理开机自启、定时任务同步及 WebUI API 请求

export PATH=/koolshare/bin:/opt/bin:/opt/sbin:/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin
source /koolshare/scripts/base.sh

LOG_FILE="/tmp/woltimer.log"
WAKE_SCRIPT="/koolshare/scripts/woltimer_wake.sh"

log_msg() {
    local ts
    ts=$(TZ=UTC-8 date "+%Y-%m-%d %H:%M:%S")
    echo "[${ts}] $1" >> "${LOG_FILE}"
}

clear_cron() {
    local job_id
    for job_id in $(cru l 2>/dev/null | grep "#woltimer_" | sed -n 's/.*#\(woltimer_[^#]*\)#.*/\1/p'); do
        cru d "${job_id}" >/dev/null 2>&1
    done
}

is_valid_mac() {
    echo "$1" | grep -Eq '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$'
}

is_valid_num_range() {
    local val="$1"
    local min="$2"
    local max="$3"
    echo "${val}" | grep -Eq '^[0-9]+$' || return 1
    [ "${val}" -ge "${min}" ] && [ "${val}" -le "${max}" ]
}

is_valid_week() {
    # 允许 * 或 0-7 的逗号分隔组合（如 1,2,3,4,5）
    echo "$1" | grep -Eq '^(\*|[0-7](,[0-7])*)$'
}

apply_cron() {
    clear_cron

    local enable
    enable=$(dbus get woltimer_enable)
    if [ "${enable}" != "1" ]; then
        log_msg "[系统] 定时唤醒总开关已关闭，已清空全部定时任务"
        return 0
    fi

    local rules_b64
    rules_b64=$(dbus get woltimer_rules_b64)
    if [ -z "${rules_b64}" ]; then
        log_msg "[系统] 已启用定时唤醒，当前无规则"
        return 0
    fi

    local idx=0
    local active_count=0
    local tmp_rules="/tmp/woltimer_rules.tmp"
    echo "${rules_b64}" | base64 -d 2>/dev/null > "${tmp_rules}"

    while IFS='|' read -r r_enable r_name r_mac r_hour r_min r_week r_iface _rest || [ -n "${r_enable}" ]; do
        idx=$((idx + 1))
        [ -z "${r_mac}" ] && continue
        [ "${r_enable}" != "1" ] && continue

        # 去掉前导零避免部分 cron 解析异常（保留单个 0）
        r_hour=$(echo "${r_hour}" | sed 's/^0\+\([0-9]\)/\1/')
        r_min=$(echo "${r_min}" | sed 's/^0\+\([0-9]\)/\1/')

        if ! is_valid_mac "${r_mac}"; then
            log_msg "[系统] 规则 #${idx} (${r_name}) MAC 无效，已跳过"
            continue
        fi
        if ! is_valid_num_range "${r_hour}" 0 23 || ! is_valid_num_range "${r_min}" 0 59; then
            log_msg "[系统] 规则 #${idx} (${r_name}) 时间无效 (${r_hour}:${r_min})，已跳过"
            continue
        fi
        if ! is_valid_week "${r_week}"; then
            log_msg "[系统] 规则 #${idx} (${r_name}) 星期设置无效 (${r_week})，已跳过"
            continue
        fi

        cru a "woltimer_${idx}" "${r_min} ${r_hour} * * ${r_week} ${WAKE_SCRIPT} rule ${idx}"
        active_count=$((active_count + 1))
    done < "${tmp_rules}"

    rm -f "${tmp_rules}"
    log_msg "[系统] 定时任务已同步，当前生效规则数：${active_count}"
}

get_active_cron_count() {
    cru l 2>/dev/null | grep -c "#woltimer_"
}

get_clients() {
    local tmp_data="/tmp/woltimer_clients.tmp"
    local mac_re='^[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]$'
    : > "${tmp_data}"

    # 1. 网络地图自定义设备名 (custom_clientlist: <Name>MAC>...)
    nvram get custom_clientlist 2>/dev/null | tr '<' '\n' | awk -F'>' -v re="${mac_re}" '
        NF >= 2 && $2 ~ re {
            printf "1|%s|%s|\n", toupper($2), $1
        }
    ' >> "${tmp_data}"

    # 2. 静态 DHCP 列表 (dhcp_staticlist: <MAC>IP>DNS>Name 或 <MAC>IP>Name)
    nvram get dhcp_staticlist 2>/dev/null | tr '<' '\n' | awk -F'>' -v re="${mac_re}" '
        NF >= 2 && $1 ~ re {
            name = (NF >= 4 && $4 != "") ? $4 : ((NF == 3 && $3 != "") ? $3 : "")
            printf "2|%s|%s|%s\n", toupper($1), name, $2
        }
    ' >> "${tmp_data}"

    # 3. 当前 DHCP 租约 (dnsmasq.leases: expire MAC IP hostname clientid)
    if [ -f "/var/lib/misc/dnsmasq.leases" ]; then
        awk -v re="${mac_re}" '
            NF >= 4 && $2 ~ re {
                name = ($4 == "*") ? "" : $4
                printf "3|%s|%s|%s\n", toupper($2), name, $3
            }
        ' /var/lib/misc/dnsmasq.leases >> "${tmp_data}"
    fi

    # 4. ARP 邻居表 (/proc/net/arp: IP HW Flags MAC Mask Device)
    if [ -f "/proc/net/arp" ]; then
        awk -v re="${mac_re}" '
            NR > 1 && $4 ~ re && $4 != "00:00:00:00:00:00" {
                printf "4|%s||%s\n", toupper($4), $1
            }
        ' /proc/net/arp >> "${tmp_data}"
    fi

    # 按 MAC 去重合并，输出: name|mac|ip
    awk -F'|' '
        {
            mac = $2
            name = $3
            ip = $4
            gsub(/\|/, " ", name)
            if (!(mac in seen)) {
                seen[mac] = 1
                order[++n] = mac
            }
            if (names[mac] == "" && name != "") names[mac] = name
            if (ips[mac] == "" && ip != "") ips[mac] = ip
        }
        END {
            for (i = 1; i <= n; i++) {
                mac = order[i]
                nm = names[mac]
                if (nm == "") nm = (ips[mac] != "") ? ("设备 " ips[mac]) : ("设备 " substr(mac, 13))
                printf "%s|%s|%s\n", nm, mac, ips[mac]
            }
        }
    ' "${tmp_data}"

    rm -f "${tmp_data}"
}

# 入口分发
case "$1" in
start|start_nat)
    apply_cron
    ;;
stop)
    clear_cron
    ;;
restart)
    apply_cron
    ;;
*)
    # 由软件中心 WebUI /_api/ 调用：$1 为请求 ID，$2 为动作名
    ACTION="$2"
    case "${ACTION}" in
    save)
        apply_cron
        COUNT=$(get_active_cron_count)
        http_response "ok|${COUNT}"
        ;;
    wake)
        MAC=$(dbus get woltimer_wake_mac)
        IFACE=$(dbus get woltimer_wake_iface)
        NAME_B64=$(dbus get woltimer_wake_name_b64)
        OUT=$(/bin/sh "${WAKE_SCRIPT}" manual "${MAC}" "${IFACE}" "${NAME_B64}" 2>&1)
        RC=$?
        [ -n "${OUT}" ] && log_msg "[手动] 调试输出：${OUT}"
        if [ "${RC}" = "0" ]; then
            http_response "ok"
        else
            http_response "fail"
        fi
        ;;
    status)
        COUNT=$(get_active_cron_count)
        LOG_B64=""
        if [ -f "${LOG_FILE}" ]; then
            LOG_B64=$(tail -n 50 "${LOG_FILE}" | base64 | tr -d '\n')
        fi
        http_response "${COUNT}|${LOG_B64}"
        ;;
    clear_log)
        : > "${LOG_FILE}"
        http_response "ok"
        ;;
    clients)
        CLIENTS_B64=$(get_clients | base64 | tr -d '\n')
        http_response "${CLIENTS_B64}"
        ;;
    *)
        http_response "unknown_action"
        ;;
    esac
    ;;
esac
