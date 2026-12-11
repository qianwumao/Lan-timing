#!/bin/sh
source /koolshare/scripts/base.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

module="woltimer"

echo_date "开始卸载定时唤醒 (${module}) 插件..."

# 停止并清理所有定时任务
if [ -f "/koolshare/scripts/woltimer_config.sh" ]; then
    /bin/sh /koolshare/scripts/woltimer_config.sh stop >/dev/null 2>&1
fi

# 删除开机自启软链接与插件文件
rm -f /koolshare/init.d/S99woltimer.sh
rm -f /koolshare/scripts/woltimer_config.sh
rm -f /koolshare/scripts/woltimer_wake.sh
rm -f /koolshare/webs/Module_woltimer.asp
rm -f /koolshare/res/icon-woltimer.png
rm -f /tmp/woltimer.log

# 清理 dbus 配置
for key in $(dbus list woltimer_ | cut -d "=" -f 1); do
    dbus remove "$key"
done
for key in $(dbus list softcenter_module_${module}_ | cut -d "=" -f 1); do
    dbus remove "$key"
done

# 删除自身卸载脚本
rm -f /koolshare/scripts/uninstall_${module}.sh

echo_date "定时唤醒插件已完全卸载。"
exit 0
