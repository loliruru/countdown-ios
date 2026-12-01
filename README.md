# 时刻 · Countdown

原生 iPhone 应用，最低 iOS 26.0。直接打开 `Countdown.xcodeproj` 并选择共享的 `Countdown` scheme。SwiftUI 界面、SwiftData 本地存储，应用项目没有第三方运行时依赖。

## 功能

| 页面 | 功能 |
| --- | --- |
| 倒计时 | 单次、每日、工作日、周末、自定义星期。创建、编辑、删除、排序和选择恢复。日历单位与总自然日，详情和根据真实时间绘制的进度环。 |
| 正数时 | 从保存的开始时刻累计。未来开始时等待。完整项目管理、显示格式、图标、照片背景与项目主题。 |
| 时间透镜 | 日、周、月、年、工作、农历、自定义区间。工作日和跨午夜、非工作日显示策略、手动农历边界、隐藏、恢复、编辑和排序。 |
| 时间计算器 | 日期差、未来推算、过去推算。方向、日历单位、自然日和实际整小时。保留模式、输入和时区。 |
| 上下班倒计时 | 锁屏行内、圆形和矩形小组件。可自定义班次、工作日、午休、节假日和补班，并启用锁屏实时活动与灵动岛。 |
| 通用 | 四个原生 Liquid Glass Tab、工具栏、玻璃悬浮操作、浅／深色、自动配色、Dynamic Type、VoiceOver 标签及减少动态效果。支持应用内的 SF Symbols 图标、用户自定义字符及照片。 |

当前记录、选中项和排序存于设备。项目保留创建时区。Android 手机上已有数据的跨系统导入另行确认。照片由系统 PhotosPicker 导入，应用保存所选图片的沙盒副本。

## 架构

| 位置 | 职责 |
| --- | --- |
| `Countdown/Domain` | 值模型、可注入时钟／日历／时区的 TimeEngine、Foundation 中文历法边界适配。 |
| `Countdown/Data` | SwiftData v1 schema、串行仓储、应用沙盒图片与缓存。增删改、重排及相关选择在仓储中提交。 |
| `Countdown/Features` | MVVM 视图与表单、选中状态、默认值和 UserDefaults。 |
| `Countdown/Shared`、`CountdownWidgets` | App Group 保存工作安排。WidgetKit 提供锁屏时间线，ActivityKit 提供同一班次的锁屏与灵动岛实时活动。 |
| `Countdown/Design` | 色彩、表面、SF Symbols、预览、刻度、数字动画与无障碍样式。 |
| `Tests` | Foundation XCTest、SwiftData 与永久媒体集成测试、XCUITest。 |

倒计时与正数时按保存锚点和即时采样重新计算，UI 不累计秒数。表盘以创建到目标或上次到下次发生为区间。农历按非闰正月初一求边界，包含与 Android 相同且经香港天文台校准的 2027-02-06 边界。计算器的本地日期解析与 ISO 时刻分离，极端日期越界返回可显示错误。

## 构建与测试

仅运行 Foundation 算法套件，可在 macOS 或 WSL 的 Swift 6.2 以上环境使用：

```bash
swift test
```

在 Mac 上运行整个方案时，将 `<UDID>` 替换为 `xcrun simctl list devices available` 中的 iOS 26 iPhone 模拟器 ID：

```bash
xcodebuild test -project Countdown.xcodeproj -scheme Countdown \
  -destination 'platform=iOS Simulator,id=<UDID>' \
  -parallel-testing-enabled NO \
  -resultBundlePath build/Countdown-tests.xcresult
```

GitHub Actions 在 macOS Runner 的 iOS 26 模拟器执行时间核心、集成及界面 XCTest，并生成设备归档。手动运行可选 `standalone_core` 以额外执行 macOS 上的 SwiftPM XCTest。构建成功时 `Countdown-iOS-builds` 包含模拟器 App ZIP、未签名设备归档 ZIP、待开发者重签的 IPA 和 SHA-256 摘要。`Countdown-build-evidence` 保存工具链、构建及测试日志和 XCTest 结果包。在仓库 **Actions → Build and Test Countdown for iOS** 可查看运行。

## 在 iPhone 安装开发版本

1. 在 Mac 上使用带 iOS 26 SDK 的 Xcode 打开 `Countdown.xcodeproj`。
2. 在 **Xcode → Settings → Accounts** 登录 Apple 账户。为 `Countdown` 和 `CountdownWidgets` 两个 target 启用自动签名，选择同一个 Team，并为两个 App ID 注册同一个 App Group。工程级构建设置 `COUNTDOWN_APP_GROUP` 默认是 `group.com.countdownstudio.countdown`，同时用于两个 target 的运行时配置和 entitlements。若改用自己的组，更新这一构建设置。若更换主 App 的 Bundle Identifier，扩展也应使用它的子标识。
3. 连接并解锁 iPhone，按提示信任 Mac。若 Xcode 要求，在 iPhone 的 **设置 → 隐私与安全性 → 开发者模式** 启用并按系统提示重启。
4. 在 Xcode 选择 `Countdown` scheme 和已连接 iPhone，按 **⌘R** 构建、签名并安装。

模拟器 App 用于模拟器。CI 设备归档需适当的开发或分发签名和配置描述文件，方可安装在实体设备。

待重签的 IPA 会保留两个目标的 App Group 声明。签名前，在 Apple Developer 后台为主 App `com.countdownstudio.countdown` 和扩展 `com.countdownstudio.countdown.widgets` 的显式 App ID 都开启 App Groups，分配同一个组，并为两个 App ID 分别重新生成真机描述文件。默认组是 `group.com.countdownstudio.countdown`。如果签名团队使用其他组，在 GitHub Actions 手动构建时填写 `app_group`。生成的主 App 和扩展会使用同一个组。

使用同一 Team 的证书和各自的描述文件签署主 App 和扩展。可在 Windows 或 macOS 先检查两份描述文件，再检查签名方交付的 IPA。

```sh
python scripts/check_device_app_group.py --profiles "<主 App 的描述文件>" "<扩展的描述文件>"
python scripts/check_device_app_group.py "<已签名的 IPA 路径>"
```

使用自定义 App Group 时，在检查描述文件的命令末尾传入 `--group "<App Group>"`。检查会报告 App ID、Team 或 App Group 不匹配的目标。检查在本地执行。若 iOS 接受覆盖安装，打开 App 一次即可把原有班表发布到已获授权的共享容器。

## 锁屏倒计时与灵动岛

在 App 的 **设置 → 上下班倒计时** 编辑工作安排。时间透镜「今日工作」、锁屏小组件和实时活动共用这份班表。然后可在 iPhone 锁屏编辑界面添加「上下班倒计时（自动）」。已经添加旧版的用户需要移除旧版并添加自动版一次。默认班次为设备当前时区的周一至周五 09:00–18:00，扣除 12:00–13:00 午休。节假日和补班按日期逐一配置并覆盖每周规则。跨午夜班次按上班当天判断，午休仅扣除与班次重叠的时间。

升级时优先采用已有的自定义锁屏班表。锁屏班表仍为默认班次且旧透镜修改过班次时，沿用旧透镜的班次、时区和原有工时规则。旧透镜的非工作日显示偏好也会迁移到这份设置。

班表先保存在 App 内，再同步到共享容器。如果 iOS 未向 App 提供共享容器，设置页会提示小组件无法同步，已保存的班表仍可在 App 内恢复。App 再次进入前台时会尝试同步。

App 保存班表后会请求 WidgetKit 刷新，小组件自动读取共享班表。工作中显示距下班的倒计时，下班后显示「已下班」。上班前和休息日显示当前状态，矩形小组件也可显示上班的时间点。

若锁屏仍显示占位，在 App 的 **设置 → 上下班倒计时 → 锁屏同步** 查看共享班表是否已发布、iOS 是否报告已添加自动版，以及扩展是否已为当前班表生成时间线。可以点按「重新检查锁屏同步」请求刷新。WidgetKit 决定何时显示新时间线。

当扩展绘制占位时，小组件显示「等待班表载入」。隐私遮盖时显示「班表已隐藏」。示例倒计时和进度条仅用于小组件图库预览。

| 内容 | 由谁更新 |
| --- | --- |
| 倒计时和进度条 | iOS 用 SwiftUI 原生计时文字和日期进度从系统时钟计算。已显示的小组件可在 App 挂起或被上滑退出后继续计时。正常显示时计时精度为秒，少于一小时会省略小时。常亮低亮度状态的显示频率和精度由 iOS 决定。 |
| 工作百分比和状态标签 | 今日工作透镜与小组件统一显示两位小数。锁屏数字按 WidgetKit 预排的采样及班次边界更新，常规采样间隔约 5 分钟，实际显示时间由 iOS 决定。圆形进度在午休边界随 WidgetKit 时间线暂停或恢复。 |
| 实时活动 | 默认关闭。启用后，App 在前台开启当前班次，或通过 ActivityKit 安排下个班次并由系统在开始时提醒。仍在显示的活动在系统处理下班时间时呈现完成状态，App 在下次前台同步时提交最终状态。系统在单次活动满 8 小时后收起灵动岛，已经结束的卡片可能继续留在锁屏。锁屏小组件独立继续运行。 |
| 重启 | iOS 可能在首次解锁前显示占位。首次解锁后，WidgetKit 可读取 App Group 并恢复工作安排。实时活动是否仍呈现由系统决定。 |

真机验证时，先确认三个锁屏尺寸，以及实时活动在有灵动岛的机型上的紧凑与展开视图。对以下场景分别记录小组件和实时活动的显示结果。

| 场景 | 验证方式 |
| --- | --- |
| 正常离开、后台挂起、上滑退出 | 设定当下为工作中，分别返回主屏幕、等待系统挂起、从多任务界面上滑退出。重复点亮锁屏并比较倒计时与系统时钟。 |
| 锁屏数小时、重新解锁、设备重启 | 锁屏前记下下班时刻。数小时后点亮并解锁验证剩余时间。重启并首次解锁后，在尚未打开 App 时验证工作安排。 |
| 班次边界和午夜 | 把上班及下班设在相隔至少 5 分钟的近期时间，观察上班前、工作中和已下班。再用跨午夜班次验证午夜不切断进行中的工作。 |
| 周末和节假日 | 把当天设为节假日，次日设为特殊工作日，核对锁屏显示的下次上班时刻，并在班次开始后检查进度。 |
| 午休 | 启用扣除午休，使午休在班次中段开始。核对午休中矩形进度条暂停、下班倒计时继续，午休结束后条形进度恢复。 |
| 共用班表 | 修改下班时间后，核对「今日工作」和小组件使用同一班次和下班时刻。「今日工作」按整个班次计进度，小组件和实时活动按午休设置计工作进度。 |
| 超过 8 小时 | 在班次剩余超过 8 小时时启动实时活动。经过 8 小时确认灵动岛收起，锁屏小组件继续显示正确的下班时间及进度。 |

## 验证记录

- WSL 的 Swift 6.2.3 通过 30 项 Foundation XCTest，其中 9 项验证班次边界、跨午夜、节假日补班、午休、夏令时、WidgetKit 时间线和实时活动八小时边界。
- 本地通过 Swift 全文件语法解析、Xcode 工程引用及资源结构检查。
- GitHub Actions 已通过全部 40 项 iOS XCTest，其中新增界面测试验证了午休设置在 App 重启后恢复。模拟器包和未签名设备归档均已嵌入 Widget Extension。实体 iPhone 的签名安装、上滑退出、重启及长时间锁屏仍待验证。[成功运行](https://github.com/loliruru/countdown-ios/actions/runs/46246893191) · [构建产物](https://github.com/loliruru/countdown-ios/actions/runs/46246893191/artifacts/15304608934) · [交接状态](AGNETS.md)
