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

2026-11-29 新增上下班倒计时锁屏小组件和实时活动。班次、午休、工作日及特殊日期通过 App Group 共享。WidgetKit 预排班次切换，SwiftUI 的原生计时和日期进度独立于主 App 进程。实时活动在单次八小时到期后由系统收起灵动岛，锁屏小组件继续提供倒计时。

- WSL 通过 30 项 Foundation XCTest。Xcode CI 对源码 `9f7fbc4` 通过 40 项 iOS 测试，生成包含扩展的模拟器包和未签名设备归档。实体 iPhone 的签名安装、上滑退出、重启及长时间锁屏仍待验证。[CI 运行](https://github.com/loliruru/countdown-ios/actions/runs/46246893191) · [构建产物](https://github.com/loliruru/countdown-ios/actions/runs/46246893191/artifacts/15304608934) · [真机验证清单](README.md#锁屏倒计时与灵动岛)

2026-11-28 已实现四个原生 Tab、倒计时详情和表盘、模型和仓储、图片导入、项目与全局主题、共享 Xcode scheme、AppIcon 及 GitHub Actions。

- 宿主为 Windows，本地用 WSL 上的 Swift 6.2.3 执行了 21 个 Foundation XCTest，全部通过。Swift 全文件语法解析通过。Xcode 工程 OpenStep 格式与文件引用、共享 scheme、图标尺寸和格式、隐私清单、工作流 YAML、各 Bash 步骤和模拟器选择逻辑已作本地校验。
- 农历回归覆盖上海时区 2025 年闰月、384 天的农历年度及 2026／2027 边界。WSL Foundation 原始 2027 边界与香港天文台及 Android 校正后的日期一致。应用保留已验证的校正数据，iOS 26.5 XCTest 也已验证预期边界。
- Xcode 26.6 在 iOS 26.5 iPhone Air 模拟器通过 30 项测试，包括 21 项时间测试、6 项仓储与媒体测试、3 项界面测试。构建与未签名设备归档成功。验证源码提交 b2c9dac，运行 46129229981。[运行记录](https://github.com/loliruru/countdown-ios/actions/runs/46129229981) · [构建产物](https://github.com/loliruru/countdown-ios/actions/runs/46129229981/artifacts/15257283133) · [日志与 XCTest 结果](https://github.com/loliruru/countdown-ios/actions/runs/46129229981/artifacts/15256819841)
- 真机签名、安装、锁屏及视觉性能仍需在实体 iPhone 验证。XCUITest 验证了冷启动恢复，媒体集成测试验证了照片独立于系统选取后的临时文件。
- 用户已授权向公开仓库 loliruru/countdown-ios 提交、推送和运行 CI。工作分支 ios/native-port 是远程默认分支。App Store 发布与签名另行授权。
