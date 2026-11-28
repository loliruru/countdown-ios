# 时刻 · Countdown

原生 iPhone 应用，最低 iOS 26.0。直接打开 `Countdown.xcodeproj` 并选择共享的 `Countdown` scheme。SwiftUI 界面、SwiftData 本地存储，应用项目没有第三方运行时依赖。

## 功能

| 页面 | 功能 |
| --- | --- |
| 倒计时 | 单次、每日、工作日、周末、自定义星期。创建、编辑、删除、排序和选择恢复。日历单位与总自然日，详情和根据真实时间绘制的进度环。 |
| 正数时 | 从保存的开始时刻累计。未来开始时等待。完整项目管理、显示格式、图标、照片背景与项目主题。 |
| 时间透镜 | 日、周、月、年、工作、农历、自定义区间。工作日和跨午夜、非工作日显示策略、手动农历边界、隐藏、恢复、编辑和排序。 |
| 时间计算器 | 日期差、未来推算、过去推算。方向、日历单位、自然日和实际整小时。保留模式、输入和时区。 |
| 通用 | 四个原生 Liquid Glass Tab、工具栏、玻璃悬浮操作、浅／深色、自动配色、Dynamic Type、VoiceOver 标签及减少动态效果。支持应用内的 SF Symbols 图标、用户自定义字符及照片。 |

当前记录、选中项和排序存于设备。项目保留创建时区。Android 手机上已有数据的跨系统导入另行确认。照片由系统 PhotosPicker 导入，应用保存所选图片的沙盒副本。

## 架构

| 位置 | 职责 |
| --- | --- |
| `Countdown/Domain` | 值模型、可注入时钟／日历／时区的 TimeEngine、Foundation 中文历法边界适配。 |
| `Countdown/Data` | SwiftData v1 schema、串行仓储、应用沙盒图片与缓存。增删改、重排及相关选择在仓储中提交。 |
| `Countdown/Features` | MVVM 视图与表单、选中状态、默认值和 UserDefaults。 |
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

GitHub Actions 在 macOS Runner 的 iOS 26 模拟器执行时间核心、集成及界面 XCTest，并生成设备归档。手动运行可选 `standalone_core` 以额外执行 macOS 上的 SwiftPM XCTest。构建成功时 `Countdown-iOS-builds` 包含模拟器 App ZIP、未签名设备归档 ZIP 和 SHA-256 摘要。`Countdown-build-evidence` 保存工具链、构建及测试日志和 XCTest 结果包。在仓库 **Actions → Build and Test Countdown for iOS** 可查看运行。

## 在 iPhone 安装开发版本

1. 在 Mac 上使用带 iOS 26 SDK 的 Xcode 打开 `Countdown.xcodeproj`。
2. 在 **Xcode → Settings → Accounts** 登录 Apple 账户。在 **Countdown target → Signing & Capabilities** 启用自动签名并选 Team。若 Bundle Identifier 已被占用，改用自己的唯一标识。
3. 连接并解锁 iPhone，按提示信任 Mac。若 Xcode 要求，在 iPhone 的 **设置 → 隐私与安全性 → 开发者模式** 启用并按系统提示重启。
4. 在 Xcode 选择 `Countdown` scheme 和已连接 iPhone，按 **⌘R** 构建、签名并安装。

模拟器 App 用于模拟器。CI 设备归档需适当的开发或分发签名和配置描述文件，方可安装在实体设备。

## 验证记录

- WSL 的 Swift 6.2.3 通过 21 个时间与表盘 XCTest，包括原 Android 的月末、闰年、时区、DST、跨午夜和农历样例。
- 本地通过 Swift 全文件语法解析、Xcode 工程引用及资源结构检查。
- GitHub Actions 已使用 Xcode 26.6 在 iOS 26.5 iPhone Air 模拟器通过全部 30 项 XCTest，并生成未签名的设备归档。实体 iPhone 的签名安装、锁屏和性能仍待验证。[成功运行与构建产物](https://github.com/loliruru/countdown-ios/actions/runs/46129229981) · [交接状态](AGNETS.md)
