# 外壳与后端的接口

外壳（QML）与 `bridge.py` 之间只传 JSON 行。外壳写 `{"key":…,"value":…}`，桥接返回下列事件，每行一个或多个顶层字段。字段缺失表示未变化，值为 `null` 表示当前不可用。所有字符串为简体中文或原始名称，时间为 Unix 秒。桥接不得因单个模块失败而退出。

测试环境（`REGULUS_TEST=1`）中，涉及系统总线、声音、网络、背光与真实家目录的模块必须使用 `system/` 内的合成数据，且可由 `test {"key":"simulate.<模块>","value":{…}}` 改写。会话总线、Wayland与合成文件可以走真实代码。

## 偏好

`system/preferences.py` 的 `allowed` 给出取值，第一项为默认。`{"settings":{…}}` 在启动与每次写入后发送完整副本。

| 键 | 取值 | 含义 |
| --- | --- | --- |
| theme | auto dark light | 外观 |
| top / dock | pin peek hide | 固定、临时显示、隐藏 |
| opaque / still | 布尔 | 降低透明度、减少动态效果 |
| clients | true false | 应用采用统一外观 |
| arrange | free tile | 新窗口自由摆放或自动平铺 |
| terminal | original match | 终端配色 |
| zoom | true false | 指向时放大图标。没有 `minIcon` 的旧文件按默认值处理 |
| minIcon | true false | 最小化到应用图标。关闭后收在程序坞右侧，显示缩略图 |
| dockSize | medium small large | 程序坞大小 |
| percent | true false | 菜单栏显示电量百分比 |
| seconds | 布尔 | 时间显示秒 |
| quiet | 布尔 | 勿扰，静音通知横幅 |
| clipboard | 布尔，默认 false | 剪贴板历史采集 |
| wallpaper | 字符串 | 自选壁纸，空为自动 |
| pins | 字符串列表或 `null` | 程序坞固定项，desktop id。`null` 由外壳给出默认顺序 |
| shotTo shotDelay shotThumb shotCursor | 见源码 | 截图的去处、延时、缩略图、是否包含指针 |

选择自选壁纸后另发 `{"shade":0–1}`，为图片上缘的亮度，菜单栏据此决定文字颜色。

## 设备（电源事件触发，10 秒轮询兜底，操作后立即刷新）

正式会话通过 `NETLINK_KOBJECT_UEVENT` 接收 AC 和 BAT0 的变化。事件只触发重新读取设备，仍由原有电源策略决定动作。首批通知合并 150 毫秒，连续通知最多每秒触发一次采样。

窗口插件的 `minimized` 事件由外壳转成 `{"key":"window-motion"}`，不传窗口地址。手势沿用既有通道。开启减少动态效果后停止请求。可选的[内核模块](kernel.md)缺席时不影响桌面。

`hardware` 保留现有字段，新增：

- `mic`：`{muted, volume}` 或 `null`
- `remaining`：距离用尽或充到上限的秒数，未知为 `null`
- `health`：电池满充容量占设计容量百分比；`cycles`：循环次数，未知为 `null`
- `source`：档位来源，`auto`（按供电自动）、`manual`（本机手动）、`other`（其他程序改动）
- `fullUntil`：本次充满的截止时间，未启用为 `0`

动作沿用 `profile volume muted brightness wifi bluetooth full`，新增 `mic`（布尔，静音）。快捷键由 `{"key":"key","value":"vol+ vol- mute bright+ bright- mic play next previous"}` 之一触发，音量、亮度与麦克风完成后额外发 `{"hud":{"kind":"volume|brightness|mic","value":0–100,"muted":bool}}`。连续按键只发最终状态，不排队。

## 按需面板

外壳用 `{"key":"watch","value":["audio","network","bluetooth","media","displays"]}` 声明正在显示的面板。列表为空时停止相应轮询。首次加入立即发送一次，之后仅在内容变化时发送。

- `audio`：`{"outputs":[D],"inputs":[D]}`，`D={id,label,kind,current,available}`，`kind` 为 `speaker headphones hdmi bluetooth usb microphone other`。动作 `audio.output`、`audio.input`，值为 id。
- `network`：`{"state":"unavailable|off|disconnected|connecting|connected","ssid","strength","wired":bool,"vpn":bool,"list":[{id,ssid,strength,secure,known,state}]}`，`state` 为 `connected connecting` 或空。动作 `network.connect`（id，仅限已保存或开放网络）、`network.scan`。需要密码的新网络返回 `message`，由系统设置处理，不在外壳里收集密码。
- `devices`（蓝牙）：`{"state":"unavailable|off|on","scanning":bool,"list":[{id,name,kind,paired,battery,state}]}`，`state` 为 `connected connecting disconnecting` 或空。动作 `bluetooth.connect`、`bluetooth.disconnect`，值为 id。
- `media`：`null` 或 `{app,title,artist,playing,art,next,previous}`，`art` 只接受本地文件。动作 `media` 值为 `toggle next previous`。
- `displays`：`{"mode":"single|extend|mirror|external","outputs":[{name,label,width,height,scale,refresh,internal,active}]}`。动作 `display.mode`。
- `sensors`：`{"cpu":{use,ghz,cores,top:[{name,use,size}]},"memory":{used,total},"heat":{cpu,disk,fan},"power":{watts,state},"net":{down,up},"disk":{read,write,free,total},"trail":{cpu,heat,watts,down}}`。`use` 为百分比，全部核心合计为 100；容量为字节，速率为每秒字节，温度为摄氏度，`fan` 为每分钟转数。`state` 为 `charging discharging idle none`，读不到的值为 `null`。`trail` 每项为 `[距今秒数,数值]`，覆盖最近 5 分钟。打开时每 2 秒推送，平时每 15 秒只在桥接内记一次汇总值。

## 文件与预览

- `files` 请求值为查询词，返回 `{"files":[F],"query":词}`，`F={path,name,folder,kind,size,time}`，`kind` 为 `folder pdf image text table document sheet slides code archive audio video other`。范围只含文稿、下载、桌面、Research 四处，深度不超过 3 层，不跟随链接，忽略隐藏项。
- `open`：打开该文件。`reveal`：在文件管理器中显示。`pick.image`：打开系统的图片选择面板，选定后返回 `{"picked":地址}`。`recent`：返回 `{"recent":[F]}`，最多 8 项，同一范围内按修改时间。
- `preview`：值为路径，返回 `{"preview":P}`。`P={path,name,kind,size,time,pages,width,height,text,rows,columns,truncated,error}`。文本最多 256 KiB，表格最多 500 行 50 列。
- `preview.page`：值为 `{path,page,width}`，返回 `{"page":{path,page,image,width,height}}`，图片放在运行目录的私有缓存，随会话清除。
- 文件管理器按空格时通过会话总线 `org.gnome.NautilusPreviewer` 发来所选文件，桥接转为 `{"command":"preview"}` 与 `preview` 事件，方向键经 `preview.step`（−1 或 1）回传给文件管理器，关闭时发 `preview.close`。
- `paper.find`：`{path,text}` 返回 `{"found":[{page,excerpt,at}]}`，`excerpt` 为前后文，`at` 为命中处在其中的位置与长度。`paper.open`：`{path,page}` 用已有阅读器打开到指定页。

## 剪贴板

`clip`：`{"on":bool,"paused":bool,"items":[{id,kind,text,lines,bytes,time,pinned,image}]}`，`kind` 为 `text image files`。动作 `clip.copy`（`{id,plain}`）、`clip.pin`、`clip.remove`、`clip.clear`（保留置顶）、`clip.pause`（布尔）、`clip.find`（查询词，支持拼音）。复制完成返回 `{"copied":{id,kind}}`。采集默认关闭，带敏感标记的内容一律不记录。历史只在内存，置顶项写入 0600 私有文件。锁屏时 `items` 为空并带 `"hidden":true`。

## 截图

- `capture`：`{mode:"region|window|screen",rect:[x,y,w,h],cursor:bool,delay:秒}`，返回 `{"capture":{path,width,height,scale}}`，原图放在运行目录。
- `capture.windows`：返回 `{"windows":[{address,title,class,rect}]}`，按当前工作区前后顺序。
- `capture.export`：`{path,marks:[M],crop:[x,y,w,h],to:"file|clipboard|both"}`，`M={kind:"arrow|text|box|redact|pen",…}`，坐标为原图像素。输出为扁平 PNG，不含图层与原图元数据，返回 `{"exported":{file,width,height}}`。默认写到图片目录下的 `Screenshots`，重名加序号。`capture.discard` 删除未保存的原图。

## 打开与存储

`system/chooser.py` 以 `org.freedesktop.impl.portal.desktop.regulus` 的名义接收桌面门户的文件请求，外壳负责绘制面板。只返回用户选定的地址，读写仍由应用完成。

- `ask`：`{id,kind,title,app,label,multiple,filters,filter,choices,names,folder,name,places}`，`kind` 为 `open save folder files`。请求结束时为 `{id,closed:true}`。
- 外壳显示面板后须发 `ask.shown`（id）。3 秒内没有收到时，请求转交系统自带的对话框。
- `ask.list`：`{id,path,typed,filter,hidden}`，`typed` 表示位置由用户输入。返回 `{"listing":{id,path,name,rows,error,pick,typed,writable,chain}}`。
- `ask.done`：`{id,…}` 提交选择。存储时先检查，返回 `{"verdict":{id,state,title,detail,spare}}`，`state` 为 `exists`（重名，`spare` 是保留两者时的名称）、`low`（空间不足 1 MB）、`refused`（只读、同名文件夹等）或 `name`（名称无效）。带上 `replace`、`keep` 或 `low` 再次提交才继续，分别表示替换、保留两者和忽略空间不足。
- `ask.folder` 新建文件夹，`ask.peek` 快速预览所选项，`ask.cancel` 取消。

外壳没有运行时，会话总线用 `$XDG_RUNTIME_DIR/dbus-1/services` 中的声明启动转交进程，请求交给系统自带的对话框。声明由 `look/apply` 写入，注销后消失。

## 版本与恢复

`versions` 请求返回 `{"versions":{"project":{release,previous,source,installed,clean,rollback,undo,running},"apps":[{id,name,version}],"ubuntu":{release,kernel,updates,security,reboot,checked},"machine":{model,chip,memory,disk,host}}}`，仅读本机缓存，不联网、不升级。`doctor` 返回 `{"doctor":{"ok":bool,"items":[{name,ok,detail}]}}`。`undo` 撤销本次外观变更，返回 `message`，下次登录生效。
