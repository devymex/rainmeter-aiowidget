# 拾日 · Rainmeter 时钟、系统监控与中国节假日日历

简约的双栏桌面面板，默认 **500 × 522 px**，深色半透明，支持缩放和自定义配色。原日历、三日天气、小时天气保持 **300 × 522 px**，整体放在右侧；左侧收窄为 200 px。

![Rainmeter 实际运行截图：2026 年 10 月，含放假与补班](docs/preview.png)

- 左上圆形模拟时钟带 60 格刻度和时、分、秒三针，每秒更新；中心紧凑数字窗上行为两位小时（24 小时制），下行为分钟:秒。半透明指针叠在数字上方，数字保持清晰。
- 左下显示 CPU 使用率、已用/总物理内存及百分比、当前盘（可点击切换）的读写吞吐与空间占用百分比、活动网卡的接收/发送速率与本机 IP。CPU、内存、磁盘和网络均有实时曲线，CPU/内存/磁盘另有细进度条。
- 周一开头的完整月历，支持翻月、回到今天、选中日期。
- 中国大陆放假「休」与调休补班「班」，补班优先于普通周末。
- [Timor 节假日 API](https://timor.tech/api/holiday)：每年数据成功获取一次即本地缓存；跨年自动更新，浏览其他年份按需获取。
- [和风天气](https://dev.qweather.com/)：城市名居左，横向显示**今天、明天、后天**。标题右侧为圆圈包围的 `➤` 风向图标及风级数字，下方为天气和最低/最高气温，不设日期行和单独风力行。
- 图标使用 Unicode `➤` 渲染为透明图片，支持配色与缩放，按 16 方位旋转表示风吹向（北风向下、西南风向右上）；无持续/不定风向显示圈内圆点，无数据时隐藏图标、风级显示 `—`。完整日期、风向名称和昼夜风级可悬停查看。
- 下方增加**今日 24 小时天气**：固定 00–24 点时间轴，00、02…22 点共 12 格，温度曲线、[官方天气图标](https://icons.qweather.com/)、风力；当前时间指针每分钟重绘。
- 小时天气区高约 146 px（旧版的 3/4），不显示标题、当前时间文字或底部注释；时间及来源信息保留在悬浮提示中。
- 不设独立日期详情栏，放假、补班名称保留在日期的悬浮提示中；悬停天气可查看昼夜天气、日出日落、湿度、降水概率和缓存状态。
- 缓存跨重启保留；断网保留成功数据，过期天气显示“缓存”。

## 安装

需要 **Windows 10/11、Rainmeter 4.5+、系统自带 Windows PowerShell 5.1**，无需额外插件、Python 或 Node.js。

1. 安装 [Rainmeter](https://www.rainmeter.net/)。
2. 双击 **`Install.cmd`**，自动复制皮肤并尝试加载；无需管理员权限。
3. 若未自动出现，在 Rainmeter 管理界面中刷新全部，加载 **`ShiriCalendar / Calendar.ini`**。

也可以手动把 `ShiriCalendar` 整个文件夹复制到你的 Rainmeter `Skins` 目录。便携版/自定义目录：

```powershell
.\Install.ps1 -SkinsPath 'D:\Rainmeter\Skins' -RainmeterPath 'D:\Rainmeter\Rainmeter.exe'
```

安装更新会保留已有的配色、缩放、缓存和本地密钥，并给旧配置补充缺失的和风设置及 `MonitorDrive`。密钥保存在被 Git 忽略的 `Settings.local.inc`，不会随源码提交。`-NoActivate` 仅复制文件，不加载皮肤。

## 城市与外观

默认天气为 **北京市（纬度 39.92、经度 116.41）**。源码中的 `Settings.inc` 不含密钥；首次安装会自动创建 `ShiriCalendar/@Resources/Settings.local.inc`，请在其中填写 `QWeatherKey` 和可选的 `QWeatherCredentialId`。点击右上角 `···` 打开公开配置文件，修改后保存并**右键刷新皮肤**。例如上海：

```ini
WeatherLatitude=31.23
WeatherLongitude=121.47
WeatherTimeZone=China Standard Time
CityName=上海
Scale=1
MonitorDrive=C:
MonitorDrives=C:
```

密钥配置示例见 [`Settings.local.inc.example`](ShiriCalendar/@Resources/Settings.local.inc.example)。手动复制皮肤时，请先将其复制为 `Settings.local.inc` 并填写密钥；不要把该文件提交到 GitHub。

支持自定义字体和 RGBA 配色。详细操作、浅色配色示例和故障排查见 [`使用说明.txt`](ShiriCalendar/@Resources/使用说明.txt)。

`MonitorDrive` 选择磁盘面板监控的盘符（读写吞吐、空间占用、盘符标签都只针对该盘），例如 `C:` 或 `D:`。`MonitorDrives` 是左键点击盘符时循环切换的磁盘列表，用 `|` 分隔（如 `C:|D:|E:`）；只配一个则不切换，重新加载皮肤后回到 `MonitorDrive`。内存和磁盘使用二进制容量单位（GiB、TiB）；吞吐与网速显示 B/s、KiB/s、MiB/s。网络为当前活动网卡的实时收发速率，包含局域网通信；IP 是本机地址，不查询公网 IP。时钟采用 Windows 本地时间，与天气城市时区独立。

系统监控使用 Rainmeter 随附的 CPU、PhysicalMemory、FreeDiskSpace、UsageMonitor、NetIn/NetOut、SysInfo 功能，无需安装额外插件、管理员权限或后台采集脚本。时钟、CPU、内存、磁盘吞吐、网速每秒更新，网卡/IP 每 30 秒更新，磁盘容量每分钟更新；启动最初几秒吞吐计数器可能尚在采样。

`WeatherLatitude/WeatherLongitude` 分别为纬度/经度，支持地图常见的 4–6 位小数，请求时自动四舍五入到两位，不修改原配置。例如海淀区可填 `40.0540` / `116.3614`。纬度范围 -90 至 90，经度范围 -180 至 180，小数点使用英文句点；不再使用高德行政区编码。`CityName` 为显示名。天气日期及指针按 `WeatherTimeZone` 指定的 Windows 时区计算，不随日历翻月变化。日历本身仍用 Windows 本地日期。

> KEY 仅以明文保存在本机的 `Settings.local.inc`；请求通过 HTTPS 的 `X-QW-Api-Key` 标头认证，不放入 URL 或缓存。凭据 ID 仅用于控制台识别，不是认证 KEY。分享源码前不要包含 `Settings.local.inc`。

## 更新策略

| 数据 | 自动查询策略 |
| --- | --- |
| 年度节假日 | 查看某年首次查询，成功后该年不再自动请求 |
| 未公布年份 / 节假日请求失败 | 最多每日重试一次，不将空结果视为成功 |
| 三日预报 | 距上次尝试满 3600 秒后查询，包括失败限流 |
| 小时预报 | 独立的 3600 秒限流，一次取未来 24 小时；合并保留今天已获取的预报 |

Lua 定期在内存中检查缓存时效；首次加载、手动检查或数据到期时才启动隐藏的 PowerShell 进程，不阻塞日历。刷新/重启不会重置联网限流。缓存位于 `ShiriCalendar/@Resources/Cache/`，JSON 保存结构化数据，TSV 供 Lua 安全读取，不执行网络返回的代码。

未获取到假期安排时，日期及月份标题的悬浮提示会显示“假期安排待更新”，普通周历不代表法定上班安排。日期浏览范围为 1970–2099 年，实际节假日覆盖以接口为准。过期缓存没有某日预报时显示“暂无预报”，不会把旧日期的数据挪用到新日期。

**小时预报不是历史实测。** 和风小时接口只返回未来时段，因此首次运行当天，已经过去且从未缓存的时段显示 `—`、曲线断开。正常持续运行后，会保留之前获取的今天各小时预报；旧日期自动清理。不会用日均温、未来小时或昨天的数据填补空白。

采用和风新一代 `/weather/v1/daily` 与 `/weather/v1/hourly` 接口，不依赖即将弃用的 v7。每次更新最多各请求一次，不额外查询定位、实况或历史付费接口。和风将从 2027-01-01 起限制 API KEY 每日请求数，具体额度以控制台为准；当前按用户提供的 API KEY 认证，未创建 JWT 凭据。

旧版升级自动切换数据源和缓存格式，无须手动删除文件。重新运行 `Install.cmd` 后刷新即可；常见高德城市编码会迁移为经纬度，无法识别的旧城市会要求手动填写坐标，不会静默显示北京天气。已有和风配置、KEY 和本地密钥文件不会被覆盖。

## 开发与测试

```powershell
# PS 使用 UTF-8 BOM；Rainmeter INI/INC 和 Lua 入口使用 UTF-16 LE。
# Lua 实现文件使用不带 BOM 的 UTF-8，由 Unicode 入口加载。
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Normalize-Encoding.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Build-Grid.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Build-Hours.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\Build-WindIcons.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Data.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Install.ps1
# 安装 Lua 5.1 命令行后：
lua tests\test_calendar.lua
lua tests\test_skin.lua
lua tests\test_dashboard.lua
# 可选：独立临时配置运行真实 Rainmeter，不修改现有桌面/皮肤配置。
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Rainmeter.ps1 -SnapshotPath docs\preview.png -MonthOffset -2
# 仅沙箱布局测试：品牌处标注“LAYOUT DEMO”的整天模拟数据，不联网。
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Rainmeter.ps1 -FixtureHourly -Scale 1.25 -SnapshotPath docs\hourly-layout-test.png
```

数据及 Lua 测试使用模拟接口，不消耗天气额度；实际 Rainmeter 测试若没有新鲜缓存，仍遵循正常小时更新规则。`Update-Data.ps1 -ForceHoliday -Year 年份` 可用于人工纠正年度缓存。

## 文件结构

```text
ShiriCalendar/
  Calendar.ini                  皮肤入口
  @Resources/
    Settings.inc                城市、外观和非敏感默认值
    Settings.local.inc.example  本地 API KEY 模板（不含真实密钥）
    Grid.inc                    生成的 42 格日历布局
    Hours.inc                   生成的 12 格小时天气布局
    Dashboard.inc               左侧时钟与系统监控布局
    Fonts/qweather-icons.ttf    随皮肤加载，不安装系统字体
    Fonts/QWeather-LICENSE.txt  第三方图标许可
    Images/Wind/*.png           圆圈内 ➤ 的 16 方位透明风向图标
    Scripts/CalendarCore.lua    日期运算
    Scripts/Calendar.lua        Unicode 入口
    Scripts/CalendarUI.lua      交互、显示、刷新调度
    Scripts/Dashboard.lua       时钟指针、系统数据格式及每秒刷新
    Scripts/IconMap.lua         和风天气代码至字体图标映射
    Scripts/Data.psm1           API、校验、缓存与限流
    Scripts/Update-Data.ps1      后台入口
    Cache/                      运行时生成，不随安装复制
```

MIT License；QWeather Icons v1.8.0 为 MIT，许可随字体附带。天气数据来自和风天气，归因：https://developer.qweather.com/attribution.html 。第三方接口及数据遵循各自的使用条款。
