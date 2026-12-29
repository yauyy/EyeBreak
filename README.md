# EyeBreak 护眼番茄钟

中文 | [English](README.en.md)

常驻 macOS 菜单栏的护眼计时器：默认每专注 20 分钟提醒休息 20 秒，休息时跟着番茄仔轮流做休息动作（看远处、眨眼、闭眼放松、转眼球、喝口水、走一走），休息完撒花庆祝，再自动开始下一轮。

## 下载安装

1. 到 [Releases](../../releases/latest) 下载最新的 `EyeBreak-x.x.dmg`
2. 打开 DMG，把 EyeBreak 拖进「应用程序」
3. 第一次打开：本应用没有 Apple 开发者签名和公证，macOS 会提示「无法验证开发者」。这时打开 **系统设置 → 隐私与安全性**，在页面底部找到 EyeBreak，点「仍要打开」。之后再打开就不会提示了

也可以在终端里移除下载隔离标记，效果相同：

```bash
xattr -dr com.apple.quarantine /Applications/EyeBreak.app
```

支持 macOS 13 及以上，Apple 芯片和 Intel 芯片通用。

## 使用流程

1. 点菜单栏的番茄仔 →「开始」，进入专注倒计时（默认 20 分钟）
2. 时间到：播放提示音，鼠标所在屏幕的右上角弹出**常驻提醒面板**；番茄计时暂停，**不会重复提醒**
3. 点「开始休息」，跟着番茄仔做休息小动作（默认 20 秒）：看看远处、眨眨眼、闭眼放松、转转眼球、喝口水、走一走，每次轮换
4. 休息结束：撒花庆祝，收集一个番茄 🍅，自动开始下一轮专注
5. 不方便马上休息可以点「5 分钟后」；也可以「跳过这次」，休息中可以「提前结束」

菜单栏的番茄仔会跟着状态换表情。菜单里能看到今天收集的番茄和连续天数。

如果只想在菜单栏看休息倒计时，可以在「设置 → 休息」里关闭「显示休息倒计时弹窗」。专注到点仍会提醒，点「开始休息」后弹窗就会收起。休息结束时照常庆祝，菜单栏恢复原来的显示方式。

**省心的自动处理**
- **离开电脑**：超过 5 分钟没有键鼠操作就暂停，回来后开始新一轮（离开期间眼睛已经休息过了）
- **开会和全屏时**：麦克风被会议软件占用，或其他 App 正在全屏（看视频、演示）时，到点先不提醒，结束后再提醒
- **工作时段**：可以只在设定的时间段和工作日提醒，时段外自动暂停
- **专注模式**：在系统设置的专注模式里添加 EyeBreak 过滤条件，专注期间暂停提醒
- **退出或重启**：会记住计时状态，重新打开后接着来
- **合盖睡眠**：短暂睡眠后接着计时，睡了很久则开始新一轮

**长休息**：默认每 4 轮专注来一次 3 分钟的长休息，番茄仔会提醒你起身喝水或走一走；平时的短休息只做眼睛动作。轮数和时长在设置的「休息」里调，也可以关掉。

**暂停一段时间**：点「暂停」后，菜单里可以选 1 小时后、2 小时后或明天自动继续，看电影、开长会时不用记得回来点「继续」。

**连环提醒**：在「设置 → 连环提醒」中，设置每天的首次提醒时间，再连续添加间隔提醒，适合日常事项、用药安排、烹饪等。例如每天 08:00 提醒第一件事，5 分钟后提醒第二件，再过 10 分钟提醒第三件，实际为 08:00、08:05、08:15。每一步的间隔相对上一步，全部从首次计划时间累计；点击「知道了」不改变后续时间。后续提醒可跨午夜，但累计必须严格早于下一轮首次提醒，保存和运行时都会检查。新增、修改或重新启用后，已过的时间不补，当天还没到的提醒照常弹出。

连环提醒独立于护眼计时，在屏幕左上角常驻显示，并使用设置中的提示音。请保持 EyeBreak 运行；电脑睡眠或退出 App 期间无法准时提醒，恢复后只显示本轮最近一条到期事项和原计划时间，不连续补发历史提醒。

**可调整的设置**：菜单里直接调专注时长（5–180 分钟）和眺望时长（5–600 秒）；点「设置」（⌘,）打开设置窗口，里面有外观（跟随系统 / 浅色 / 深色）、语言（跟随系统 / 简体中文 / English）、提示音、菜单栏显示倒计时、开机自启、自动检查更新、要做的护眼动作、长休息、工作时段。外观立即生效，语言切换后可点「立即重新打开」生效。

**番茄收集**：点菜单里今天的番茄，可以展开最近 7 天的柱状图；8 个小成就在设置里的「成就」页，可查看达成条件与收集进度。

**快捷指令**：「快捷指令」App 里有开始专注、暂停计时、开始休息、跳过休息四个动作。

**外观与语言**：默认跟随系统，也可以在设置 → 通用中主动选择浅色 / 深色和简体中文 / English。

**更新**：基于 [Sparkle](https://sparkle-project.org)。有新版本时，菜单顶部会出现提示，点「更新」自动下载、校验签名、安装并重启；菜单底部也可以手动「检查更新」。从 1.2 开始支持，1.1 及更早版本需要手动安装一次 1.2。

系统开了「减少动态效果」时，撒花和番茄仔的动作会自动关闭。

- Swift + SwiftUI + AppKit，原生 `MenuBarExtra`，不显示 Dock 图标
- 支持 macOS 13.0 及以上
- 无账户、无埋点；开启 App Sandbox，不申请任何与提醒无关的权限
- 唯一的联网行为是更新：每天最多一次读取 GitHub 上的更新源 `appcast.xml`，有新版本且你同意时下载安装包，不上传任何数据；在设置里关闭「自动检查更新」后不会主动联网

## 一、用 Xcode 运行（推荐新手）

1. 双击打开 `EyeBreak.xcodeproj`
2. 顶部工具栏 Scheme 选 **EyeBreak**，目标选 **My Mac**
3. 按 `⌘R` 运行
4. 屏幕右上角菜单栏出现番茄仔图标（Dock 里不会出现图标，这是正常的）
5. 点击菜单栏的番茄仔 → 点「开始」

> 签名：工程使用「Sign to Run Locally」（本地临时签名），不需要 Apple 开发者账号。

### 快速测试提醒流程（10 秒间隔）

正式默认值是 20 分钟，测试时等 20 分钟太久：

1. Xcode 菜单 **Product → Scheme → Edit Scheme…**（`⌘<`）
2. 左侧选 **Run** → 顶部 **Arguments** 标签
3. 勾选已预置的 `-EyeBreakTestInterval 10`
4. `⌘R` 运行，面板里会出现橙色「测试模式：专注 10 秒」

其他 Debug 参数（只在 Debug 构建中生效）：

| 参数 | 作用 |
|---|---|
| `-EyeBreakAutoStart YES` | 启动后自动开始计时，不用手动点「开始」 |
| `-EyeBreakTestAway 10` | 把「离开电脑」的判定时间从 5 分钟缩短为 10 秒 |
| `-EyeBreakTestFeedURL http://127.0.0.1:8766/appcast.xml` | 改用本地更新源，用来测试自动更新 |

该参数**只在 Debug 构建中生效**，Release 构建永远是 20 分钟。测完记得取消勾选。

## 二、用命令行构建

本机如果 `xcode-select -p` 显示的是 `/Library/Developer/CommandLineTools`，需要临时指定 Xcode（或执行一次 `sudo xcode-select -s /Applications/Xcode.app` 永久切换）：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

构建 Release 版：

```bash
xcodebuild -project EyeBreak.xcodeproj -scheme EyeBreak -configuration Release -derivedDataPath ~/Library/Developer/Xcode/DerivedData/EyeBreak-build build
```

运行：

```bash
open ~/Library/Developer/Xcode/DerivedData/EyeBreak-build/Build/Products/Release/EyeBreak.app
```

运行单元测试：

```bash
xcodebuild -project EyeBreak.xcodeproj -scheme EyeBreak -derivedDataPath ~/Library/Developer/Xcode/DerivedData/EyeBreak-build test
```

截图回归：`TEST_RUNNER_EYEBREAK_SNAPSHOT_DIR=EyeBreakSnapshots xcodebuild -project EyeBreak.xcodeproj -scheme EyeBreak -derivedDataPath ~/Library/Developer/Xcode/DerivedData/EyeBreak-build test -testLanguage zh-Hans`，再将末尾语言改为 `en` 单独运行一次；不设置变量时默认跳过截图。
PNG 输出到测试 App 容器的 `tmp/EyeBreakSnapshots/`（每张图的完整路径会打印在测试日志中），文件名带语言和深浅外观；相对目录名始终解析到容器 tmp，绝对路径也必须位于该 tmp 内。

性能基准（默认跳过，约一分钟，需屏幕解锁、窗口可见并关闭系统「减少动态效果」）：`TEST_RUNNER_EYEBREAK_PERF=1 xcodebuild -project EyeBreak.xcodeproj -scheme EyeBreak -configuration Release -enableCodeCoverage NO -derivedDataPath ~/Library/Developer/Xcode/DerivedData/EyeBreak-build test -only-testing:EyeBreakTests/PerformanceBenchmarkTests -testLanguage zh-Hans ENABLE_TESTABILITY=YES`；日志中的 `EYEBREAK_PERF` 行输出各场景 CPU 百分比，也可直接设置 `EYEBREAK_PERF=1`。

构建目录放在 `~/Library/Developer/Xcode/DerivedData/` 下，而不是项目里：项目在「文稿」文件夹中，从这里运行的 App 会反复弹出访问「文稿」的权限提示。

以 10 秒测试间隔启动 Debug 版，并自动开始计时：

```bash
open ~/Library/Developer/Xcode/DerivedData/EyeBreak-build/Build/Products/Debug/EyeBreak.app --args -EyeBreakTestInterval 10 -EyeBreakAutoStart YES
```

想长期使用，可以把 `~/Library/Developer/Xcode/DerivedData/EyeBreak-build/Build/Products/Release/EyeBreak.app` 拖进「应用程序」文件夹。

打包发布用的 DMG（产物在 `dist/`）：

```bash
./scripts/package.sh
```

### 发布新版本

发布用的签名私钥由 Sparkle 的 `generate_keys` 生成，保存在发布者 Mac 的钥匙串里（请另外备份），对应的公钥写在构建设置 `SPARKLE_PUBLIC_KEY` 里。

1. 在 Xcode 里修改 `MARKETING_VERSION`（Target → General → Version），提交并推送源码；构建号默认取 git 提交数，也可用 `BUILD` 指定，但必须严格大于 Release 与 Raw 两个更新源中的最大构建号
2. 把更新说明写进 `docs/release-notes/<版本号>.md`，它会显示在 App 内的更新窗口里
3. 打包，生成 DMG 和签好名的更新源 `dist/appcast.xml`（会从钥匙串读取私钥，可能弹出授权）：

```bash
./scripts/package.sh
```

4. 先离线检查，再使用统一发布入口同步两个通道。以下以 1.8 为例，`--target` 必须是本次构建所用的、已推送的源码提交 SHA，新 Release 的 tag 会指向此提交：

```bash
./scripts/publish.sh 1.8 --check
./scripts/publish.sh 1.8 --target <源码提交SHA>
```

脚本使用现有 `dist/` 产物，不重新打包；也可用 `--dist <目录>` 指定已保存的产物。它会冻结 DMG 和 appcast 快照，使用工程中的公钥验签，检查包内版本、构建号及更新源，然后先发布安装包并从固定 Raw URL 下载核对，再更新 appcast、同步 Release。只有 Raw 和 Release 资产回读一致才报告发布完成。已有同名文件只允许相同字节，禁止覆盖历史安装包；中途失败须保留原产物，用同一命令重试。若线上已有更高构建号，旧产物重试会停止。

本脚本今后正式打包时，App 默认更新源和 appcast 下载地址均使用仓库 `feature/ymy/update-channel` 分支中的 `updates/` 目录。该分支承载已迁移用户的持续更新，**不能删除、改名或强制回退**；每次发版都必须通过上述入口同步，不能只上传 Release。发布通过原子创建远端 `feature/ymy/publish-lock` 分支实现互斥，防止多机运行本脚本时交错发布；正常退出仅清理本任务的锁，崩溃遗留锁须确认任务结束后人工处理。该约束不覆盖绕过脚本的人工修改。

当前 1.7 安装包内的默认 `SUFeedURL` 仍是原 Release 地址；已迁移本机通过持久偏好改用 Raw feed，其他旧客户端不会自动迁移。发布脚本中的 GitHub API 回退只服务于资产校验，不能证明旧客户端的原更新地址恢复。真实应用内下载、验签、安装及数据保留结果见[应用内升级验收](docs/verification/20261108-应用内升级验收.md)，与脚本离线检查、发布回读分别记录。

## 三、项目结构

```
EyeBreak/
├── EyeBreakApp.swift          应用入口、MenuBarExtra、AppDelegate（生命周期）
├── EyeBreakModel.swift        状态机：专注 → 等待休息 → 休息 → 专注，含暂停、离开、会议推迟、
│                              稍后提醒、睡眠唤醒、状态保存与恢复、防重复触发
├── EyeBreakConfig.swift       设置与状态的读写（含 Debug 测试参数）
├── BreakPanel.swift           常驻提醒悬浮面板：提醒 / 休息倒计时 / 庆祝
├── MenuContentView.swift      菜单栏弹出面板
├── SettingsWindow.swift       设置窗口：通用 / 休息 / 工作时段 / 成就 / 关于
├── Onboarding.swift           首次打开时的一页引导
├── Diagnostics.swift          复制诊断信息（只含白名单字段）
├── Theme.swift                Q 版配色、圆体字、圆角规范、胶囊按钮、圆环、开关等界面组件
├── TomatoCharacter.swift      SwiftUI 绘制的会动的番茄仔
├── RestExercise.swift         轮换的护眼小动作
├── TomatoStats.swift          番茄收集：每日数量与连续天数
├── ReminderSounds.swift       提示音与可选音效
├── SystemIdle.swift           读取键鼠空闲时间（判断是否离开）
├── MeetingDetector.swift      读取麦克风是否被占用（判断是否开会）
├── LaunchAtLogin.swift        开机自启（SMAppService）
├── AppUpdater.swift           自动更新（Sparkle）：后台检查、菜单提示、下载安装
├── ConfettiView.swift         撒花动画（SwiftUI Canvas + TimelineView）
└── Assets.xcassets            应用图标、番茄仔角色图、菜单栏表情图标
EyeBreakTests/
├── EyeBreakModelTests.swift   计时状态机单元测试（注入假时钟、空闲时间、会议状态，毫秒级跑完）
├── TomatoStatsTests.swift     番茄收集统计
└── ReminderSoundsTests.swift  提示音设置
Design/
├── icons/                     初版 SVG 图标方案（6 套，备选）
└── icons-canvas/              Q 版 Canvas 图标方案（6 套）
    ├── icons.js               所有图标的 Canvas 绘制代码
    ├── index.html             对比预览页
    └── export.html            导出页：export.html?key=A-tomato&size=128
```

### 修改应用图标

图标由 [Design/icons-canvas/icons.js](Design/icons-canvas/icons.js) 绘制。改完后：

1. 启动本地预览服务器：

```bash
python3 -m http.server 8765 --bind 127.0.0.1 --directory Design
```

2. 浏览器打开 `http://127.0.0.1:8765/icons-canvas/` 查看效果
3. 用无头 Chrome 打开 `export.html?key=A-tomato&size=N`（N 取 16、32、64、128、256、512、1024），截图后替换 `EyeBreak/Assets.xcassets/AppIcon.appiconset/icon_N.png`

每个尺寸都直接按目标像素绘制，不是从大图缩小，所以 16px 的小图也比较清晰。

### 关键设计

- **基于截止时间计时**：记录「本轮几点结束」，每秒用 `截止时间 - 当前时间` 计算剩余时间，而不是每秒减 1。Timer 回调被系统延迟也不会累计误差。
- **单一计时器**：每次创建 Timer 前先销毁旧的；「开始」在已运行时直接忽略，连点不会叠加。
- **状态机**：`idle → working ⇄ paused`，专注到点进入 `awaitingBreak`，点「开始休息」进入 `resting`，休息结束回到 `working`。
- **防重复提醒**：专注到点时先切到「等待休息」并清掉截止时间，再投递提醒；用户不操作就一直停在这个状态，同一个提醒不会反复触发。
- **离开与会议**：空闲时间用 `CGEventSource` 读取，会议用 CoreAudio 的「设备是否在别处运行」判断，都只读系统状态，不需要辅助功能、麦克风等权限。摄像头不检测，因为沙盒里读取摄像头状态需要声明摄像头权限。
- **圆角规范**：数值对齐 macOS 原生界面（按钮 8、小控件 6、设置卡片 12、提醒面板 20），统一使用 continuous 超椭圆曲线；控件贴着容器边角时保持同心（面板 20 = 按钮 8 + 边距 12），见 `Theme.Radius`。
- **常驻提醒**：系统通知横幅会自动收起，App 无法强制它常驻，所以用一个不抢焦点的悬浮面板（`NSPanel`，在所有桌面和全屏应用上方都能看到）代替系统通知，直到用户操作才会消失。也因此 App 不需要申请通知权限。
- **睡眠/唤醒**：监听 `NSWorkspace.willSleepNotification` / `didWakeNotification`。专注中短暂睡眠 → 唤醒后从原处继续；睡眠超过 5 分钟 → 算作休息，开始新一轮；已暂停 → 唤醒后仍暂停。
- **计时与界面解耦**：模型由 `AppDelegate` 持有，关闭面板不影响计时。

## 四、验收对照（PRD 第 8 节，TC-07 已按新流程调整）

| 编号 | 场景 | 验证方式 |
|---|---|---|
| TC-01 | 菜单栏出现入口 | 手动 |
| TC-02 ~ TC-06 | 开始/递减/暂停/继续/重置 | 单元测试 + 手动 |
| TC-07 | 到时一次提示音和常驻面板，不点开始休息不会重复提醒 | 单元测试 + 手动（10 秒测试间隔） |
| 新增 | 开始休息 → 倒计时 → 撒花 → 自动下一轮；跳过 / 提前结束；自定义时长 | 单元测试 + 手动 |
| TC-08 | 不依赖通知权限 | 已改为悬浮面板提醒，无需授权 |
| TC-09 | 关闭面板后继续计时 | 手动 |
| TC-10/11 | 睡眠暂停、唤醒恢复 | 单元测试 + 手动：苹果菜单 → 睡眠 |
| TC-12 | 重复点开始不叠加 | 单元测试 |
| TC-13 | 退出后不再提醒 | 单元测试 + 手动 |
| TC-14 | 提醒失败不影响计时 | 提示音播放失败时退回系统提示音，不阻断流程 |

查看运行日志（睡眠、唤醒、提醒触发）：

```bash
log stream --predicate 'subsystem == "EyeBreak"' --level info
```

## 五、常见问题

- **菜单栏找不到图标**：菜单栏图标太多时会被刘海或其他图标挤掉，可以按住 `⌘` 拖动整理图标，或退出几个其他菜单栏应用。
- **到点没看到提醒面板**：面板出现在鼠标所在屏幕的右上角。如果正在开会（麦克风被占用），提醒会等会议结束再出现。
- **开机自启没生效**：如果菜单里提示「需要在系统设置里允许」，点「去设置」，在「通用 → 登录项」里打开 EyeBreak。建议先把 App 放进「应用程序」文件夹再开启。
- **想换 Bundle ID**：在 Xcode 的 Target → Signing & Capabilities 中修改（当前为 `com.yau.EyeBreak`）。修改后系统会视为新应用，之前保存的时长设置不会带过去。

## 许可证

EyeBreak 以 [MIT 协议](LICENSE) 开源。

随 App 一起分发的第三方组件（目前是 [Sparkle](https://sparkle-project.org)）的版权与许可声明见 [EyeBreak/ThirdPartyNotices.txt](EyeBreak/ThirdPartyNotices.txt)，App 菜单底部的「许可」也能打开它。

遇到问题或有建议，欢迎在菜单底部点「反馈」，或直接到 [GitHub Issues](https://github.com/yauyy/EyeBreak/issues) 提交。
