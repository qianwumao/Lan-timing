<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd">
<html xmlns="http://www.w3.org/1999/xhtml">
<head>
<meta http-equiv="X-UA-Compatible" content="IE=Edge"/>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
<meta HTTP-EQUIV="Pragma" CONTENT="no-cache"/>
<meta HTTP-EQUIV="Expires" CONTENT="-1"/>
<link rel="shortcut icon" href="images/favicon.png"/>
<link rel="icon" href="images/favicon.png"/>
<title>软件中心 - 定时唤醒 (WOL Timer)</title>
<link rel="stylesheet" type="text/css" href="index_style.css"/>
<link rel="stylesheet" type="text/css" href="form_style.css"/>
<link rel="stylesheet" type="text/css" href="css/element.css"/>
<link rel="stylesheet" type="text/css" href="/res/softcenter.css"/>
<script type="text/javascript" src="/js/jquery.js"></script>
<script type="text/javascript" src="/state.js"></script>
<script type="text/javascript" src="/general.js"></script>
<script type="text/javascript" src="/popup.js"></script>
<script type="text/javascript" src="/res/softcenter.js"></script>
<style type="text/css">
.wol-badge {
    display: inline-block;
    padding: 2px 8px;
    border-radius: 3px;
    font-size: 12px;
    font-weight: bold;
}
.wol-badge-on {
    background: #28a745;
    color: #fff;
}
.wol-badge-off {
    background: #6c757d;
    color: #fff;
}
.wol-table {
    width: 100%;
    border-collapse: collapse;
    margin-top: 8px;
}
.wol-table th, .wol-table td {
    border: 1px solid #3a4651;
    padding: 7px 6px;
    text-align: center;
    font-size: 12px;
}
.wol-table th {
    background: rgba(0, 0, 0, 0.25);
    color: #fff;
}
.wol-btn-sm {
    padding: 3px 8px;
    margin: 0 2px;
    border: 1px solid #4e6375;
    border-radius: 3px;
    background: #2c3e50;
    color: #fff;
    cursor: pointer;
    font-size: 12px;
}
.wol-btn-sm:hover {
    background: #3d566e;
}
.wol-btn-wake {
    background: #1f6f43;
    border-color: #2b8a57;
}
.wol-btn-wake:hover {
    background: #288a55;
}
.wol-btn-del {
    background: #7c2d2d;
    border-color: #9e3b3b;
}
.wol-btn-del:hover {
    background: #9e3b3b;
}
.wol-week-group label {
    display: inline-block;
    margin-right: 10px;
    cursor: pointer;
    user-select: none;
}
.wol-preset-btn {
    padding: 2px 7px;
    margin-left: 6px;
    border: 1px solid #4e6375;
    border-radius: 3px;
    background: rgba(255,255,255,0.08);
    color: #ddd;
    cursor: pointer;
    font-size: 11px;
}
.wol-preset-btn:hover {
    background: rgba(255,255,255,0.18);
}
.wol-log-box {
    width: 98%;
    height: 150px;
    background: #1b2228;
    color: #cfd8dc;
    border: 1px solid #3a4651;
    font-family: Consolas, Menlo, monospace;
    font-size: 12px;
    padding: 6px;
    resize: vertical;
}
.wol-tip {
    color: #9fb3c8;
    font-size: 12px;
    margin-left: 8px;
}
.wol-toast {
    display: none;
    padding: 8px 12px;
    margin: 8px 0;
    border-radius: 4px;
    font-size: 13px;
    background: #1f4f6b;
    color: #fff;
}
</style>
<script type="text/javascript">
var dbus = {};
var rules = [];
var clients = [];
var editingIndex = -1;

var WEEK_LABELS = {
    "1": "周一",
    "2": "周二",
    "3": "周三",
    "4": "周四",
    "5": "周五",
    "6": "周六",
    "0": "周日"
};

function utf8ToBase64(str) {
    if (!str) return "";
    try {
        var bytes = new TextEncoder().encode(str);
        var bin = "";
        for (var i = 0; i < bytes.length; i++) {
            bin += String.fromCharCode(bytes[i]);
        }
        return btoa(bin);
    } catch (e) {
        return btoa(unescape(encodeURIComponent(str)));
    }
}

function base64ToUtf8(b64) {
    if (!b64) return "";
    try {
        var bin = atob(b64.replace(/\s+/g, ""));
        var bytes = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) {
            bytes[i] = bin.charCodeAt(i);
        }
        return new TextDecoder().decode(bytes);
    } catch (e) {
        try {
            return decodeURIComponent(escape(atob(b64.replace(/\s+/g, ""))));
        } catch (e2) {
            return "";
        }
    }
}

function escapeHtml(str) {
    return String(str || "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

function pad2(num) {
    var n = parseInt(num, 10);
    if (isNaN(n) || n < 0) n = 0;
    return n < 10 ? "0" + n : "" + n;
}

function normalizeMac(mac) {
    return String(mac || "").trim().replace(/-/g, ":").toUpperCase();
}

function isValidMac(mac) {
    return /^([0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(mac);
}

function formatWeekText(week) {
    if (!week || week === "*") return "每天";
    if (week === "1,2,3,4,5") return "工作日 (周一~五)";
    if (week === "6,0" || week === "0,6") return "周末 (周六、日)";
    var parts = week.split(",");
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        if (WEEK_LABELS[parts[i]]) out.push(WEEK_LABELS[parts[i]]);
    }
    return out.length ? out.join("、") : week;
}

function showToast(msg, isError) {
    var $t = $("#wol_toast");
    $t.css("background", isError ? "#8b2c2c" : "#1f5f3d").text(msg).stop(true, true).fadeIn(150);
    setTimeout(function() {
        $t.fadeOut(400);
    }, 3200);
}

function initTimeSelects() {
    var hHtml = "";
    for (var h = 0; h < 24; h++) {
        hHtml += '<option value="' + pad2(h) + '">' + pad2(h) + ' 时</option>';
    }
    $("#rule_hour").html(hHtml);

    var mHtml = "";
    for (var m = 0; m < 60; m++) {
        mHtml += '<option value="' + pad2(m) + '">' + pad2(m) + ' 分</option>';
    }
    $("#rule_min").html(mHtml);
}

function parseRulesFromB64(b64) {
    var list = [];
    if (!b64) return list;
    var text = base64ToUtf8(b64);
    var lines = text.split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        var cols = line.split("|");
        if (cols.length < 6) continue;
        list.push({
            enable: cols[0] === "1" ? "1" : "0",
            name: cols[1] || "未命名设备",
            mac: normalizeMac(cols[2]),
            hour: pad2(cols[3]),
            min: pad2(cols[4]),
            week: cols[5] || "*",
            iface: cols[6] || ""
        });
    }
    return list;
}

function encodeRulesToB64(list) {
    if (!list || !list.length) return "";
    var lines = [];
    for (var i = 0; i < list.length; i++) {
        var r = list[i];
        var safeName = String(r.name || "未命名设备").replace(/[\|\r\n]/g, " ").trim();
        var safeIface = String(r.iface || "").replace(/[\|\r\n\s]/g, "");
        lines.push([
            r.enable === "1" ? "1" : "0",
            safeName,
            normalizeMac(r.mac),
            pad2(r.hour),
            pad2(r.min),
            r.week || "*",
            safeIface
        ].join("|"));
    }
    return utf8ToBase64(lines.join("\n") + "\n");
}

function renderRulesTable() {
    var $tbody = $("#wol_rules_tbody");
    if (!rules.length) {
        $tbody.html('<tr><td colspan="6" style="color:#9fb3c8;padding:16px;">暂无定时唤醒规则，请在下方选择设备并添加规则后点击“保存并应用”。</td></tr>');
        return;
    }
    var html = "";
    for (var i = 0; i < rules.length; i++) {
        var r = rules[i];
        var checked = r.enable === "1" ? "checked" : "";
        html += '<tr>';
        html += '<td><input type="checkbox" ' + checked + ' onchange="toggleRuleEnable(' + i + ', this.checked)" /></td>';
        html += '<td>' + escapeHtml(r.name) + (r.iface ? ' <span style="color:#8fa6bc;">(' + escapeHtml(r.iface) + ')</span>' : '') + '</td>';
        html += '<td style="font-family:Consolas,monospace;">' + escapeHtml(r.mac) + '</td>';
        html += '<td style="font-family:Consolas,monospace;font-weight:bold;">' + pad2(r.hour) + ':' + pad2(r.min) + '</td>';
        html += '<td>' + escapeHtml(formatWeekText(r.week)) + '</td>';
        html += '<td>'
            + '<button type="button" class="wol-btn-sm wol-btn-wake" onclick="wakeNow(' + i + ')">立即唤醒</button>'
            + '<button type="button" class="wol-btn-sm" onclick="editRule(' + i + ')">编辑</button>'
            + '<button type="button" class="wol-btn-sm wol-btn-del" onclick="deleteRule(' + i + ')">删除</button>'
            + '</td>';
        html += '</tr>';
    }
    $tbody.html(html);
}

function toggleRuleEnable(idx, isChecked) {
    if (!rules[idx]) return;
    rules[idx].enable = isChecked ? "1" : "0";
}

function setWeekPreset(type) {
    $(".wol-week-cb").prop("checked", false);
    if (type === "all") {
        $(".wol-week-cb").prop("checked", true);
    } else if (type === "workday") {
        ["1", "2", "3", "4", "5"].forEach(function(d) {
            $("#week_" + d).prop("checked", true);
        });
    } else if (type === "weekend") {
        $("#week_6, #week_0").prop("checked", true);
    }
}

function getSelectedWeeks() {
    var selected = [];
    var order = ["1", "2", "3", "4", "5", "6", "0"];
    for (var i = 0; i < order.length; i++) {
        if ($("#week_" + order[i]).is(":checked")) {
            selected.push(order[i]);
        }
    }
    if (selected.length === 7) return "*";
    return selected.join(",");
}

function applyWeekCheckboxes(week) {
    $(".wol-week-cb").prop("checked", false);
    if (!week || week === "*") {
        $(".wol-week-cb").prop("checked", true);
        return;
    }
    var parts = week.split(",");
    for (var i = 0; i < parts.length; i++) {
        $("#week_" + parts[i].trim()).prop("checked", true);
    }
}

function renderClientSelect(selectedMac, fallbackName) {
    var $sel = $("#rule_device");
    var html = '<option value="">-- 请选择局域网设备 --</option>';
    var found = false;
    var targetMac = normalizeMac(selectedMac || "");

    for (var i = 0; i < clients.length; i++) {
        var c = clients[i];
        var label = c.name + " (" + (c.ip ? c.ip + " - " : "") + c.mac + ")";
        var selAttr = (targetMac && c.mac === targetMac) ? ' selected="selected"' : '';
        if (selAttr) found = true;
        html += '<option value="' + escapeHtml(c.mac) + '" data-name="' + escapeHtml(c.name) + '"' + selAttr + '>' + escapeHtml(label) + '</option>';
    }

    if (targetMac && !found) {
        var fbName = fallbackName || "已保存设备";
        html += '<option value="' + escapeHtml(targetMac) + '" data-name="' + escapeHtml(fbName) + '" selected="selected">' + escapeHtml(fbName + " (" + targetMac + ")") + '</option>';
    }

    $sel.html(html);
}

function loadClients(showNotice) {
    var currentMac = $("#rule_device").val() || "";
    var currentName = $("#rule_device option:selected").attr("data-name") || "";
    var id = parseInt(Math.random() * 100000000);
    var postData = {
        "id": id,
        "method": "woltimer_config.sh",
        "params": ["clients"],
        "fields": {}
    };
    $("#refresh_clients_btn").prop("disabled", true).text("获取中...");
    $.ajax({
        url: "/_api/",
        cache: false,
        type: "POST",
        dataType: "json",
        data: JSON.stringify(postData),
        success: function(res) {
            $("#refresh_clients_btn").prop("disabled", false).text("刷新设备列表");
            clients = [];
            if (res && typeof res.result === "string" && res.result) {
                var text = base64ToUtf8(res.result);
                var lines = text.split(/\r?\n/);
                for (var i = 0; i < lines.length; i++) {
                    var line = lines[i].trim();
                    if (!line) continue;
                    var cols = line.split("|");
                    if (cols.length < 2) continue;
                    var mac = normalizeMac(cols[1]);
                    if (!isValidMac(mac)) continue;
                    clients.push({
                        name: cols[0] || ("设备 " + mac.slice(-5)),
                        mac: mac,
                        ip: cols[2] || ""
                    });
                }
            }
            renderClientSelect(currentMac, currentName);
            $("#client_count_tip").text("已自动获取 " + clients.length + " 台设备");
            if (showNotice) {
                showToast("已刷新局域网设备列表，共 " + clients.length + " 台设备。");
            }
        },
        error: function() {
            $("#refresh_clients_btn").prop("disabled", false).text("刷新设备列表");
            $("#client_count_tip").text("获取设备列表失败");
            if (showNotice) {
                showToast("获取设备列表失败，请重试。", true);
            }
        }
    });
}

function resetRuleForm() {
    editingIndex = -1;
    $("#rule_form_title").text("添加定时唤醒规则");
    $("#rule_submit_btn").val("添加到列表");
    $("#rule_cancel_btn").hide();
    renderClientSelect("", "");
    $("#rule_hour").val("08");
    $("#rule_min").val("00");
    $("#rule_iface").val("");
    setWeekPreset("all");
}

function editRule(idx) {
    var r = rules[idx];
    if (!r) return;
    editingIndex = idx;
    $("#rule_form_title").text("编辑规则 #" + (idx + 1));
    $("#rule_submit_btn").val("更新此规则");
    $("#rule_cancel_btn").show();
    renderClientSelect(r.mac, r.name);
    $("#rule_hour").val(pad2(r.hour));
    $("#rule_min").val(pad2(r.min));
    $("#rule_iface").val(r.iface || "");
    applyWeekCheckboxes(r.week);
}

function deleteRule(idx) {
    if (!confirm("确定删除规则「" + rules[idx].name + "」吗？（删除后需点击“保存并应用”生效）")) return;
    rules.splice(idx, 1);
    if (editingIndex === idx) resetRuleForm();
    renderRulesTable();
}

function submitRuleForm() {
    var $opt = $("#rule_device option:selected");
    var mac = normalizeMac($("#rule_device").val());
    var name = ($opt.attr("data-name") || "").trim();
    var hour = $("#rule_hour").val();
    var min = $("#rule_min").val();
    var week = getSelectedWeeks();
    var iface = $("#rule_iface").val().trim();

    if (!mac || !isValidMac(mac)) {
        alert("请从下拉列表中选择需要唤醒的局域网设备！");
        $("#rule_device").focus();
        return;
    }
    if (!name) {
        name = "设备 " + mac.slice(-5);
    }
    if (!week) {
        alert("请至少勾选一个重复星期！");
        return;
    }

    var item = {
        enable: "1",
        name: name,
        mac: mac,
        hour: hour,
        min: min,
        week: week,
        iface: iface
    };

    if (editingIndex >= 0 && rules[editingIndex]) {
        item.enable = rules[editingIndex].enable;
        rules[editingIndex] = item;
        showToast("已更新规则，请点击“保存并应用”使配置生效。");
    } else {
        rules.push(item);
        showToast("已添加到列表，请点击“保存并应用”使配置生效。");
    }
    resetRuleForm();
    renderRulesTable();
}

function getDbusData() {
    $.ajax({
        type: "GET",
        url: "/_api/woltimer_",
        dataType: "json",
        async: false,
        success: function(data) {
            dbus = (data && data.result && data.result[0]) ? data.result[0] : {};
            $("#woltimer_enable").prop("checked", dbus["woltimer_enable"] === "1");
            $("#woltimer_iface").val(dbus["woltimer_iface"] || "br0");
            $("#wol_version").text("v" + (dbus["woltimer_version"] || "1.0.1"));
            rules = parseRulesFromB64(dbus["woltimer_rules_b64"] || "");
            renderRulesTable();
        }
    });
}

function saveConfig() {
    var iface = $("#woltimer_iface").val().trim() || "br0";
    var dbus_post = {};
    dbus_post["woltimer_enable"] = $("#woltimer_enable").is(":checked") ? "1" : "0";
    dbus_post["woltimer_iface"] = iface;
    dbus_post["woltimer_rules_b64"] = encodeRulesToB64(rules);

    var id = parseInt(Math.random() * 100000000);
    var postData = {
        "id": id,
        "method": "woltimer_config.sh",
        "params": ["save"],
        "fields": dbus_post
    };

    $("#save_btn").prop("disabled", true).val("正在应用...");
    $.ajax({
        url: "/_api/",
        cache: false,
        type: "POST",
        dataType: "json",
        data: JSON.stringify(postData),
        success: function(res) {
            $("#save_btn").prop("disabled", false).val("保存并应用");
            showToast("配置已保存并同步到路由器定时任务！");
            refreshStatus();
        },
        error: function() {
            $("#save_btn").prop("disabled", false).val("保存并应用");
            showToast("保存失败，请检查路由器连接状态。", true);
        }
    });
}

function wakeNow(idx) {
    var r = rules[idx];
    if (!r) return;
    var iface = r.iface || $("#woltimer_iface").val().trim() || "br0";
    var id = parseInt(Math.random() * 100000000);
    var postData = {
        "id": id,
        "method": "woltimer_config.sh",
        "params": ["wake"],
        "fields": {
            "woltimer_wake_mac": r.mac,
            "woltimer_wake_iface": iface,
            "woltimer_wake_name_b64": utf8ToBase64(r.name)
        }
    };
    $.ajax({
        url: "/_api/",
        cache: false,
        type: "POST",
        dataType: "json",
        data: JSON.stringify(postData),
        success: function(res) {
            if (res && res.result === "ok") {
                showToast("已向「" + r.name + "」(" + r.mac + ") 发送唤醒包！");
            } else {
                showToast("发送唤醒包失败，请查看下方日志。", true);
            }
            refreshStatus();
        },
        error: function() {
            showToast("请求失败，请重试。", true);
        }
    });
}

function refreshStatus() {
    var id = parseInt(Math.random() * 100000000);
    var postData = {
        "id": id,
        "method": "woltimer_config.sh",
        "params": ["status"],
        "fields": {}
    };
    $.ajax({
        url: "/_api/",
        cache: false,
        type: "POST",
        dataType: "json",
        data: JSON.stringify(postData),
        success: function(res) {
            if (!res || typeof res.result !== "string") return;
            var sep = res.result.indexOf("|");
            var count = sep >= 0 ? res.result.substring(0, sep) : res.result;
            var logB64 = sep >= 0 ? res.result.substring(sep + 1) : "";
            var n = parseInt(count, 10) || 0;
            if ($("#woltimer_enable").is(":checked") && n > 0) {
                $("#wol_status_badge").attr("class", "wol-badge wol-badge-on").text("运行中（已生效 " + n + " 条定时任务）");
            } else if ($("#woltimer_enable").is(":checked")) {
                $("#wol_status_badge").attr("class", "wol-badge wol-badge-off").text("已启用（当前无生效规则）");
            } else {
                $("#wol_status_badge").attr("class", "wol-badge wol-badge-off").text("未启用");
            }
            var logText = base64ToUtf8(logB64);
            $("#wol_log_area").val(logText || "暂无执行日志。");
            var ta = document.getElementById("wol_log_area");
            if (ta) ta.scrollTop = ta.scrollHeight;
        }
    });
}

function clearLog() {
    var id = parseInt(Math.random() * 100000000);
    var postData = {
        "id": id,
        "method": "woltimer_config.sh",
        "params": ["clear_log"],
        "fields": {}
    };
    $.ajax({
        url: "/_api/",
        cache: false,
        type: "POST",
        dataType: "json",
        data: JSON.stringify(postData),
        success: function() {
            $("#wol_log_area").val("暂无执行日志。");
            showToast("日志已清空。");
        }
    });
}

function menu_hook(title, tab) {
    tabtitle[tabtitle.length - 1] = new Array("", "定时唤醒");
    tablink[tablink.length - 1] = new Array("", "Module_woltimer.asp");
}

function init() {
    show_menu(menu_hook);
    initTimeSelects();
    resetRuleForm();
    getDbusData();
    loadClients(false);
    refreshStatus();
}
</script>
</head>
<body onload="init();">
<div id="TopBanner"></div>
<div id="Loading" class="popup_bg"></div>
<iframe name="hidden_frame" id="hidden_frame" src="" width="0" height="0" frameborder="0"></iframe>
<table class="content" align="center" cellpadding="0" cellspacing="0">
    <tr>
        <td width="17">&nbsp;</td>
        <td valign="top" width="202">
            <div id="mainMenu"></div>
            <div id="subMenu"></div>
        </td>
        <td valign="top">
            <div id="tabMenu" class="submenuBlock"></div>
            <table width="98%" border="0" align="left" cellpadding="0" cellspacing="0">
                <tr>
                    <td align="left" valign="top">
                        <table width="760px" border="0" cellpadding="5" cellspacing="0" bordercolor="#6b8fa3" class="FormTitle" id="FormTitle">
                            <tr>
                                <td bgcolor="#4D595D" colspan="3" valign="top">
                                    <div>&nbsp;</div>
                                    <div class="formfonttitle">定时唤醒 (WOL Timer) <span id="wol_version" style="font-size:12px;color:#9fb3c8;"></span></div>
                                    <div style="float:right; width:15px; height:25px; margin-top:-20px">
                                        <img id="return_btn" onclick="reload_Soft_Center();" align="right" style="cursor:pointer;position:absolute;margin-left:-30px;margin-top:-25px;" title="返回软件中心" src="/images/backprev.png" onmouseover="this.src='/images/backprevhover.png'" onmouseout="this.src='/images/backprev.png'" />
                                    </div>
                                    <div style="margin:10px 0 10px 5px;" class="splitLine"></div>
                                    <div class="SimpleNote">
                                        <span>定时向指定局域网设备发送 Wake-on-LAN (WOL) 魔术包，支持自动获取设备列表、多设备与自定义星期/时间规则，重启路由器后自动恢复。</span>
                                    </div>

                                    <div id="wol_toast" class="wol-toast"></div>

                                    <!-- 基础设置 -->
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" style="margin-top:10px;">
                                        <thead>
                                            <tr><td colspan="2">基础设置</td></tr>
                                        </thead>
                                        <tr>
                                            <th width="28%">启用定时唤醒</th>
                                            <td>
                                                <div class="switch_field" style="display:table-cell;vertical-align:middle;">
                                                    <label for="woltimer_enable">
                                                        <input id="woltimer_enable" class="switch" type="checkbox" style="display:none;" />
                                                        <div class="switch_container">
                                                            <div class="switch_bar"></div>
                                                            <div class="switch_circle transition_style"><div></div></div>
                                                        </div>
                                                    </label>
                                                </div>
                                                <span style="margin-left:14px;vertical-align:middle;">
                                                    <span id="wol_status_badge" class="wol-badge wol-badge-off">检测中...</span>
                                                </span>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>默认局域网接口</th>
                                            <td>
                                                <input type="text" id="woltimer_iface" class="input_15_table" value="br0" maxlength="16" />
                                                <span class="wol-tip">华硕路由器局域网网桥默认为 br0，一般无需修改</span>
                                            </td>
                                        </tr>
                                    </table>

                                    <!-- 规则列表 -->
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" style="margin-top:12px;">
                                        <thead>
                                            <tr><td>定时唤醒规则列表</td></tr>
                                        </thead>
                                        <tr>
                                            <td style="padding:8px;">
                                                <table class="wol-table">
                                                    <thead>
                                                        <tr>
                                                            <th width="7%">启用</th>
                                                            <th width="20%">设备名称</th>
                                                            <th width="22%">MAC 地址</th>
                                                            <th width="11%">唤醒时间</th>
                                                            <th width="18%">重复周期</th>
                                                            <th width="22%">操作</th>
                                                        </tr>
                                                    </thead>
                                                    <tbody id="wol_rules_tbody"></tbody>
                                                </table>
                                            </td>
                                        </tr>
                                    </table>

                                    <!-- 添加/编辑规则 -->
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" style="margin-top:12px;">
                                        <thead>
                                            <tr><td colspan="2" id="rule_form_title">添加定时唤醒规则</td></tr>
                                        </thead>
                                        <tr>
                                            <th width="28%">选择局域网设备</th>
                                            <td>
                                                <select id="rule_device" class="input_option" style="width:330px;">
                                                    <option value="">正在自动获取路由器设备列表...</option>
                                                </select>
                                                <button type="button" id="refresh_clients_btn" class="wol-btn-sm" style="margin-left:6px;" onclick="loadClients(true)">刷新设备列表</button>
                                                <div class="wol-tip" id="client_count_tip" style="margin:4px 0 0 0;">自动读取路由器网络地图、DHCP 静态/动态列表与 ARP 表</div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>唤醒时间</th>
                                            <td>
                                                <select id="rule_hour" class="input_option" style="width:78px;"></select>
                                                <select id="rule_min" class="input_option" style="width:78px;margin-left:6px;"></select>
                                                <span class="wol-tip">基于路由器系统时间 (24小时制)</span>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>重复周期</th>
                                            <td>
                                                <div class="wol-week-group" style="margin-bottom:6px;">
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_1" value="1" /> 周一</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_2" value="2" /> 周二</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_3" value="3" /> 周三</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_4" value="4" /> 周四</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_5" value="5" /> 周五</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_6" value="6" /> 周六</label>
                                                    <label><input type="checkbox" class="wol-week-cb" id="week_0" value="0" /> 周日</label>
                                                </div>
                                                <div>
                                                    <span style="font-size:11px;color:#9fb3c8;">快捷选择：</span>
                                                    <button type="button" class="wol-preset-btn" onclick="setWeekPreset('all')">每天</button>
                                                    <button type="button" class="wol-preset-btn" onclick="setWeekPreset('workday')">工作日</button>
                                                    <button type="button" class="wol-preset-btn" onclick="setWeekPreset('weekend')">周末</button>
                                                </div>
                                            </td>
                                        </tr>
                                        <tr>
                                            <th>自定义接口（可选）</th>
                                            <td>
                                                <input type="text" id="rule_iface" class="input_15_table" placeholder="留空使用默认接口" maxlength="16" />
                                            </td>
                                        </tr>
                                        <tr>
                                            <th></th>
                                            <td>
                                                <input type="button" id="rule_submit_btn" class="button_gen" value="添加到列表" onclick="submitRuleForm();" />
                                                <input type="button" id="rule_cancel_btn" class="button_gen" value="取消编辑" onclick="resetRuleForm();" style="display:none;margin-left:8px;" />
                                            </td>
                                        </tr>
                                    </table>

                                    <!-- 保存按钮 -->
                                    <div class="apply_gen" style="margin-top:14px;">
                                        <input id="save_btn" class="button_gen" type="button" value="保存并应用" onclick="saveConfig();" />
                                    </div>

                                    <!-- 运行日志 -->
                                    <table width="100%" border="1" align="center" cellpadding="4" cellspacing="0" bordercolor="#6b8fa3" class="FormTable" style="margin-top:14px;">
                                        <thead>
                                            <tr>
                                                <td>
                                                    执行日志（最近 50 条）
                                                    <span style="float:right;">
                                                        <button type="button" class="wol-btn-sm" onclick="refreshStatus()">刷新日志</button>
                                                        <button type="button" class="wol-btn-sm wol-btn-del" onclick="clearLog()">清空日志</button>
                                                    </span>
                                                </td>
                                            </tr>
                                        </thead>
                                        <tr>
                                            <td style="text-align:center;padding:8px;">
                                                <textarea id="wol_log_area" class="wol-log-box" readonly="readonly"></textarea>
                                            </td>
                                        </tr>
                                    </table>

                                </td>
                            </tr>
                        </table>
                    </td>
                </tr>
            </table>
        </td>
    </tr>
</table>
<div id="footer"></div>
</body>
</html>
