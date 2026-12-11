#!/bin/sh
source /koolshare/scripts/base.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

DIR=$(cd "$(dirname "$0")"; pwd)
MODEL=$(nvram get productid)
module="woltimer"
TITLE="定时唤醒"
DESCRIPTION="定时向指定局域网设备发送 Wake-on-LAN 唤醒包"
VERSION="1.0.5"

# 校验软件中心环境
if [ ! -d "/koolshare" ]; then
    echo_date "未检测到 /koolshare 目录，请确认已安装 KoolCenter 软件中心！"
    exit 1
fi

echo_date "开始安装 ${TITLE} (${module}) v${VERSION} ..."

# 若已安装旧版本，先清理定时任务
if [ -f "/koolshare/scripts/woltimer_config.sh" ]; then
    echo_date "检测到已安装旧版本，正在保留配置并更新文件..."
    /bin/sh /koolshare/scripts/woltimer_config.sh stop >/dev/null 2>&1
fi

# 复制插件文件
cp -rf "${DIR}/scripts/"* /koolshare/scripts/
cp -rf "${DIR}/webs/"* /koolshare/webs/
cp -rf "${DIR}/res/"* /koolshare/res/
cp -rf "${DIR}/uninstall.sh" /koolshare/scripts/uninstall_${module}.sh

# 设置可执行权限
chmod 755 /koolshare/scripts/woltimer_*.sh
chmod 755 /koolshare/scripts/uninstall_${module}.sh

# 创建开机自启软链接（软件中心启动阶段自动恢复定时任务）
[ ! -L "/koolshare/init.d/S99woltimer.sh" ] && ln -sf /koolshare/scripts/woltimer_config.sh /koolshare/init.d/S99woltimer.sh

# 初始化默认配置（不覆盖已有配置）
[ -z "$(dbus get woltimer_enable)" ] && dbus set woltimer_enable="0"
[ -z "$(dbus get woltimer_iface)" ] && dbus set woltimer_iface="br0"
[ -z "$(dbus get woltimer_rules_b64)" ] && dbus set woltimer_rules_b64=""

# 注册软件中心插件信息
dbus set woltimer_version="${VERSION}"
dbus set softcenter_module_${module}_install="1"
dbus set softcenter_module_${module}_version="${VERSION}"
dbus set softcenter_module_${module}_name="${module}"
dbus set softcenter_module_${module}_title="${TITLE}"
dbus set softcenter_module_${module}_description="${DESCRIPTION}"

# 如果原本已启用，则重新加载定时任务
if [ "$(dbus get woltimer_enable)" = "1" ]; then
    /bin/sh /koolshare/scripts/woltimer_config.sh start >/dev/null 2>&1
fi

# 清理离线安装临时目录
rm -rf /tmp/${module}* >/dev/null 2>&1

echo_date "${TITLE} v${VERSION} 安装完成！请前往软件中心打开插件进行配置。"
exit 0
