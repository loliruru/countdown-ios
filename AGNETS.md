# Countdown iOS 交接

## 工作边界

- iOS 工作目录为 C:\Dev\Codex\iPhone\countdown。
- Android 基准为 C:\Dev\Codex\Android\Countdown，分支 phase-8-finish，提交 a08f0bb。该项目只读。
- 用户授权在 iOS 目录内完整实施，并指定 https://github.com/loliruru/countdown-ios.git。已将本地 origin 指向该仓库。提交、公开推送及外部发布须遵守当前对话的明确授权。
- 使用 Swift、SwiftUI、SwiftData 和 iOS 26.0。保持四个 Tab、本地存储和原生体验。Android 现有用户数据导入需要独立确认。

## 业务基准

- 倒计时使用真实目标时刻，支持单次和星期组合。正数时使用真实开始时刻，未来开始时保持零。两者保留排序、选择、日历单位、总自然日、内置图标、自定义 Emoji、照片图标和背景。正式图标使用 SF Symbols，自定义 Emoji 是已有用户输入类型。
- 时间透镜包含本日、本周、本月、本年、今日工作、中国农历年度、自定义区间。保留工作日、跨午夜、隐藏、管理、手动农历边界和选中状态。
- 计算器包含日期差、未来推算、过去推算。按年、月、日、小时、分钟、秒顺序运算，保留输入和时区。
- 默认记录创建时区。星期一为周首。时分秒按真实时间轴，年月日按公历逐项计算。农历用 Foundation 中文历法和已核对的历法基准。
- iPhone 增加倒计时详情、动画表盘及重复快捷选择。固定表盘由创建至目标，循环表盘由上次至本次。应用内自动色保留原动态颜色开关的角色。浅色、深色和跟随系统可选。

## 当前状态

2026-11-28 已实现四个原生 Tab、倒计时详情和表盘、模型和仓储、图片导入、项目与全局主题、共享 Xcode scheme、AppIcon 及 GitHub Actions。

- 宿主为 Windows，本地用 WSL 上的 Swift 6.2.3 执行了 21 个 Foundation XCTest，全部通过。Swift 全文件语法解析通过。Xcode 工程 OpenStep 格式与文件引用、共享 scheme、图标尺寸和格式、隐私清单、工作流 YAML、各 Bash 步骤和模拟器选择逻辑已作本地校验。
- 农历回归覆盖上海时区 2025 年闰月、384 天的农历年度及 2026／2027 边界。WSL Foundation 原始 2027 边界与香港天文台及 Android 校正后的日期一致。应用保留已验证的校正数据，等待 Darwin XCTest 验证。
- 原生编译、SwiftData／媒体 XCTest、XCUITest、CI 归档和真机视觉性能需要 macOS Runner 或 Xcode，执行情况单独记录。工作流产物包括无签名设备归档及模拟器应用。
- 用户已授权将当前 iOS 项目提交并推送到公开仓库 loliruru/countdown-ios，以及运行并跟进 GitHub Actions。工作分支为 ios/native-port。远程仓库接入时没有提交。App Store 发布与签名另行授权。
