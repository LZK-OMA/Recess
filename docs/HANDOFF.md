# Recess R15 · 开发与维护

<a id="current"></a>
<a id="r15"></a>
## 稳定版本

[R15 稳定标签](https://github.com/LZK-OMA/Recess/tree/r15-stable)包含本轮整理后的说明，应用代码与 [e036777](https://github.com/LZK-OMA/Recess/commit/e036777b288c6312fa72f51ae27b0854786a99db) 一致。R15 是交付轮次，[v1.3](PRD-v1.3.md) 是产品需求版本。Xcode 工程的应用版本仍为 `0.1.0`，构建号为 `1`。

首次运行见[项目首页](../README.md)。若需单独下载稳定版，在 Mac 上选择存放项目的位置，执行以下命令。Git 会新建一个 `Recess-R15` 目录。

```sh
git clone --branch r15-stable --single-branch https://github.com/LZK-OMA/Recess.git Recess-R15
open Recess-R15/app/Recess.xcodeproj
```

按标签克隆后会停在该版本。演示时选择 **Recess** 共享方案、普通 Debug、iPhone 16 Pro 模拟器，按 ⌘R。可先离线完成[快速验收](TEST-v1.3.md#quick)。在这份副本中使用真实 AI 时，按[配置说明](DEEPSEEK.md#current)单独准备 `Recess-R15/api.md`。

## 工程结构

| 位置 | 维护时从哪里看起 |
| --- | --- |
| [应用入口](../app/Recess/App/RecessApp.swift) · [界面](../app/Recess/Features/) | SwiftUI 展示首页、建议、休息中和结束页。设置、留言、语音输入和授权均有独立控件 |
| [业务逻辑](../app/Recess/Domain/) | [RestViewModel](../app/Recess/Domain/RestViewModel.swift) 串联状态与操作。RestDraft、RestRoutine、RestSession 分别处理输入、分段和计时。RestArchive 保存本轮快照及可选反馈 |
| [同济直连](../app/Recess/Domain/TongjiAssistant.swift) · [回复核验](../app/Recess/Domain/Assistance.swift) | 使用 URLSession 和 Swift 并发。确认后才发送，等待期间可直接开始[本机方案](../app/Recess/Domain/LocalFallback.swift)，过期回复失效 |
| [到点提醒](../app/Recess/Services/BreakReminders.swift) · [语音输入](../app/Recess/Features/VoiceInputSession.swift) · [音频控制](../app/Recess/Features/GuideControls.swift) | 检查系统授权、设备能力、耳机路由及前后台切换。计时按截止时间恢复 |
| [通用样式](../app/Recess/DesignSystem/) · [插画](Design/Recess-D-v1.3/Artwork.md) · [环境音](../app/Recess/Ambience/) | SwiftUI 独立绘制按钮、文字和计时器。三段环境音由 Sound 生成，在本机处理过循环衔接与音量 |
| [单元测试](../app/RecessTests/) · [界面测试](../app/RecessUITests/) · [测试脚本](../server/) | SwiftPM 覆盖核心逻辑，Xcode 运行 iOS 测试。server 目录保留回环服务、日志工具和旧版代理实验，普通 App 直接连接同济平台 |

<a id="tests"></a>
## 选择测试范围

下列命令均从仓库根目录执行。仅复查界面和主要操作时参考[快速验收](TEST-v1.3.md#quick)。表内项数按 R15 脚本的选择范围计算，实际完成情况见[验收记录](TEST-v1.3.md)。

| 目标 | 命令 | 条件与范围 |
| --- | --- | --- |
| 核心逻辑 | `swift test --package-path app` | macOS 14+ 或 Linux，Swift 6.0.3 已验证。追加 `-c release` 可检查 Release |
| Node 工具 | `node --test server/*.test.mjs` | Node.js 22+，在 Bash 或 Zsh 下运行 |
| 脚本异常处理 | `bash server/test-demo.test.sh` | 使用替身命令验证失败、中断与结果记录，无需 Xcode |
| Mac 常规回归 | `bash server/test-demo.sh` | 普通阶段预计 99 项单元测试和 23 项 UI 测试，另有 4 项回环测试 |
| Mac 软件键盘专项 | `bash server/test-demo.sh --focused` | 在模拟器 I/O → Keyboard 断开硬件键盘映射。普通阶段预计 8 项单元和 3 项 UI，另有 4 项回环测试 |
| 仅检查回退 | `bash server/test-fallback.sh` | 只运行 4 项回环测试，覆盖慢响应、回复被拒和学习记录保留 |

Mac 脚本需要 Xcode 16+、iOS 18+ 的 iPhone 16 Pro 模拟器和 Node.js 22+。使用专用模拟器，自动化期间避免人工点击。常规回归与键盘专项选择一项即可。两者均只运行指定的用例。需要检查整个共享方案时可在 Xcode 中按 ⌘U。

### 如何判断脚本结果

- 普通阶段输出目录包含 `Demo.xcresult`、`ordinary.log` 和 `stages.txt`。若用例执行完毕但有失败，脚本继续回环并保留失败状态。构建失败或中断会跳过回环。
- 回环使用 `127.0.0.1:18787`，模拟 4 次延迟请求和 3 次校验请求，不使用真实密钥。普通目录的 `fallback.log` 指向独立目录，其中有 `Fallback.xcresult` 和 `fixture.log`。
- 先看 `stages.txt` 与脚本退出码，再在 Xcode 打开相应的 `.xcresult` 查找首个失败和截图。回环的 3 秒目标只适用于受控测试。普通直连可在等待时使用本机方案，在线等待上限为 8 秒。
- **演示前用普通 Debug 重新按 ⌘R**，确认看不到「本机模拟服务」，「设置 → 开发预览 → 留言整理」为「关闭模拟」。反馈只附必要的脱敏信息，不分享密钥、真实留言、请求头或完整工作目录。

<a id="b01"></a>
## 到点提醒专项

在已开机、解锁的专用模拟器上安装普通 Debug，先退出旧进程并清理旧测试通知。运行 [test-b01.mjs](../server/test-b01.mjs) 时不要传入会停用通知的 `-recess-ui-testing`。每轮开始前录制模拟器画面，保持设备唤醒。

```sh
xcrun simctl list devices booted
UDID='替换为专用模拟器的完整 UDID'
OUT=$(mktemp -d "${TMPDIR:-/tmp}/Recess-R15.XXXXXX")
node server/test-b01.mjs "$UDID" natural "$OUT"
# 核对第一轮后点「继续学习」，退出测试进程，清除上一轮通知再执行下一行
node server/test-b01.mjs "$UDID" early "$OUT"
```

按终端提示在 5 分钟内开始计时。两次都需要在提示时展开通知中心，保持到脚本截图，再收起。结合 `06-notifications.png`、录屏和 `events.log` 判断结果。脚本能检查调度和撤销请求，系统是否实际送达需看通知中心。

| 场景 | 操作与预期 |
| --- | --- |
| 自然到点 | 开启提醒并允许通知。选图书馆、2 分钟、「眼睛酸」和「坐久了」，便签用「回来核对第 8 页」。切到后台，第 70 秒脚本激活 App，应在第二段且剩约 50 秒。按提示再次回主屏。到点后仅一条「休息时间到了」，不含留言 |
| 提前结束 | 选 1 分钟，等提示点「提前结束」，在结束页停留至截图后退到主屏。跨过原截止时间，核对撤销请求和通知中心，应无本轮新增提醒 |

## 历史资料

调研与设计原稿见[选题资料](Research/README.md)和[设计稿](Design/Recess-D-v1.3/README.md)。需要追溯旧版时，可直接打开文档整理前的[产品需求 v1.2](https://github.com/LZK-OMA/Recess/blob/e036777b288c6312fa72f51ae27b0854786a99db/docs/PRD.md)、[开发记录](https://github.com/LZK-OMA/Recess/blob/e036777b288c6312fa72f51ae27b0854786a99db/docs/HANDOFF.md)和[历轮验证结果](https://github.com/LZK-OMA/Recess/blob/e036777b288c6312fa72f51ae27b0854786a99db/docs/TEST-v1.3.md)。
