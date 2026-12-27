# Recess · iOS 开发交接

## v1.3 · 窗边的五分钟

参照 [PRD v1.3](PRD-v1.3.md) 和[四页效果图](Design/Recess-D-v1.3/README.md)。首页默认选中 5 分钟，一键开始、按感受选方案和「让 AI 帮我选」同屏。纯便签独立于需求描述。分段休息、跳过、恢复和反馈隔离见 [RestRoutine](../app/Recess/Domain/RestRoutine.swift) 与 [RoutineTests](../app/RecessTests/RoutineTests.swift)。插画在 [Window.xcassets](../app/Recess/Window.xcassets/)。

- Windows 与 WSL 已核对资源文件，Swift 6.0.3 的核心测试 Debug 和 Release 各 160 项、Node 测试 53 项、演示脚本的 9 个替身场景均通过。iOS 源文件已在普通、Debug、Debug 加 RECESS_FIXTURE 三种条件下完成语法解析。尚未用 Apple SDK 编译，未调用真实模型。
- 在 Mac 上用普通 Debug 跑一次 `bash server/test-demo.sh`，保留两个结果包。重点核对普通结果中的 Q1 首页、V06 建议、V05 第三段静休与 V06 结束页截图。跳过会把省下的时间转给静休，自动化截图的剩余时间会不同于设计稿。另核对大字号、后台跨段与到点提醒。只跑 `--focused` 会漏掉新增路径。
- [离线演示与样本](../README.md#在模拟器里重现四页设计)使用本机规则，适合核对学习卡与组合。真实 AI 仍需单独验证同济代理、每次授权、超时与更正。按 [V01～V10](PRD-v1.3.md#acceptance) 记录实际结果。

## 历史基线 · v1.2 模拟器交付 · 2026-12-27

R9 测试基线为 `ce39c1f`。此次修复基于该提交，保留 [PRD v1.2](PRD.md) 的默认 05:00、自定时长与原有 AI、校验、回退和个性化推荐。**新版返回卡和回环 UI 仍需 Mac 模拟器复测。**

### R9 反馈与处理

- 对照仓库外 `../测试/Recess-Test-R9-ce39c1f-poSUPb.zip` 的反馈、日志、UI 层级、失败末帧和人工截图。iPhone 16 Pro 模拟器、iOS 18.0、Xcode 16.0 上，普通 Debug 通过 13/14，Q1～Q6 和 3 项替身单测通过。人工核对后台跨过截止时间、回到 05:00、最大字号滚动后开始与只计时均通过。两项回环未启动，未调用真实模型。
- Q8 在 `ordinary.log` 第 2811 行报键盘焦点缺失。最大字号下 `card.nextAction` 可点，但点击后 XCTest 无法输入。两栏提示被截断，输入框中心与水平滚动条的辅助功能区域重叠。人工能点击并输入，尚不能确认滚动条拦截了点击。此次人工诊断未保存，后续路径仍待验证。
- 两栏改用随字号调整高度的多行编辑器，短提示与焦点框都不接收触摸。自动化在目标栏获焦后才输入，逐字核对保存前后的内容。最大字号用例继续走到计时、提前结束、展开原话和回首页。C 用例另核对手改保留了原有阅读位置。
- R9 普通阶段退出码为 65，脚本提前结束。现在普通 XCTest 用例失败后仍会执行回环，保留首个失败退出码。构建失败或中断时，`stages.txt` 标明 `fallback=skipped`。回环失败也会核对请求数量，不补发。

### 修复后的本地验证

- WSL Swift 6.0.3 定向 Debug 单测 **70/70**。其中新增取消授权后旧确认失效、手改两栏、原话保留、回首页清理和零请求的测试，R9 漏跑的非法时长单测也已通过。
- 对 35 个 Swift 文件按 iOS 18 模拟器目标做了语法检查，无条件标记、`DEBUG`、`DEBUG RECESS_FIXTURE` 三种配置均通过。尚未用 Xcode 编译 SwiftUI 或运行模拟器。
- Git Bash 的三个验收相关脚本均通过 `bash -n`。脚本离线测试 **9/9**，包含普通失败后继续回环、双失败和请求数量异常。用替身模拟了 Xcode 和 Node 的输出，未启动回环服务，未调用真实模型。

```sh
swift test --package-path app --filter 'AssistanceFlowTests|DeepSeekFlowTests|RestViewModelTests|RestDraftTests'
bash server/test-demo.test.sh
```

### 可转发给 dsh

> 请在含本次修复的工作副本根目录运行 `bash server/test-demo.sh --focused` 一次。用 Xcode 16+、iOS 18+ 的 iPhone 16 Pro 模拟器、Node.js 22+，不需要真机、密钥或线上代理。若系统默认指向 CommandLineTools，先执行 `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，确认 `node -v` 可用。回传普通目录的 `stages.txt`、`ordinary.log`、`Demo.xcresult`、`fallback.log` 和回环目录的 `fixture.log`、`Fallback.xcresult`。缺测请说明原因。演示前用 Xcode 打开 `app/Recess.xcodeproj`，选普通 Debug、Recess 和 iPhone 16 Pro，按 ⌘R。

- 定向共 6 项。普通 Debug 跑 2 项 UI（最大字号取消授权并手改两栏、默认字号手改下一步）与 2 项单测（非法时长、取消授权后手改全程零发送）。再由脚本独立跑 2 项回环 UI。查看「Q8-大字号编辑两栏」「Q8-大字号返回卡」，核对「核对第二列」「已看第一列」及展开后的完整原话。若焦点失败，附上未获焦截图和首条错误。
- 如需完整覆盖，改用 `bash server/test-demo.sh`，共 11 项普通 UI、5 项单测、2 项回环 UI。不要接着再跑一次回环。按 [Q1～Q8](PRD.md#71-本次改版必过路径) 核对首页、启动、时长、恢复、多选、反馈、留言和授权。测试用独立存档。Q8 注入最大辅助字号并检查实际环境标记。默认字号留一张首屏截图，人工确认两个按钮无需滚动即可点到。
- 延迟测试要看到 `consent.fixture` 才能发送。检查 2800、0、8000、5000 ms 各收到一次，顺序按 XCTest 实际执行为准。C 首次采纳、手改后 `preservedManual`、再改 1 分钟保留不离座与静音。A 和 C 两次回退分别记录 `terminalMs`、`renderMs`、`localVisibleMs`，最后一项均须 ≤3000。缺测单列，保留原话和两栏直到结束页。无需十批或额外实发。
- 约 90 秒的[演示路线](../README.md#约-90-秒的离线演示)全程可离线。演示一句话时可在「设置 → 开发预览」选择「本机规则模拟」，现场明确说明。只有主动选择「用 AI 整理」并确认才发送，真实联调另按 [DeepSeek 说明](DEEPSEEK.md)操作。

### 本版行为与回归边界

| 入口 | 实现与检查 |
| --- | --- |
| 开始 | 仅新一轮用 `RestDraft.fresh`。时长滚轮暂存选择，确定后才改草稿。1～30 分钟都能本机静休、只计时、带原话和手改卡。原有截止时间恢复、24 小时过期、静音延长 60 秒沿用同一份快照 |
| 感受 | 常用四项，更多四项，按可行性与固定优先序推荐。只想安静优先。排除看远后重排，理由使用同一份可选集合。多选及无精确映射的感受留在草稿里，旧单状态协议、存档和历史键不变 |
| 留言 | 默认未手选时可按明确休息分句预填，手点 5 分钟同样算手选。取消不应用改口。2 分钟改口可本机开始或保留限制重选，绝不发这条改口。改动原话会清除关联卡，改条件保留手改卡。输入框支持系统粘贴，未添加语音入口 |
| 计时与结束 | 只根据截止时间计时。通知文案区分关闭、拒绝和已排程。耳机引导仍须手动播放。结束页先显示下一步，再显示进度，只有原话时直接显示，无任务不画空卡 |

### R8 反馈与处理

仓库外 `../测试/Recess-Test-R8-fast-0c6aee5-V48E1A/` 的 `反馈.md`、`fixture.log`、`ui.log` 对应旧提交。Swift 定向 8/8，Xcode UI 1/2。A 5000 ms 回退为 2901 + 22 = **2923 ms 可见**。C 2800 ms 正常对照在 2901 ms 触发 `clientDeadline`，2917 ms 看到静休，未采纳。后续 0 和 8000 ms 请求均未到达。R8 没有证据能确定是哪个阶段吃掉了余量。

新版在用户打开联网核对页时初始化无缓存会话，此时不创建请求、不发送。确认后直接在后台任务发起和复核，主线程依请求 ID、当前页面和截止时间采纳。受控服务把第一次构造 Node `Response` 的成本放入完整模拟等待期间，仍按原延迟返回，再由代理正常校验。新增 `[fixture.timing]` 记录模拟服务各阶段耗时。未改生产代理、提示词、数量与否定校验、阅读位置或完整分句规则。60 秒空闲上限、2.8 秒上游、2.9 秒复核和 3 秒可见目标保持不变。

### R9 前的本地验证记录

- Windows / WSL Swift 6.0.3 核心定向测试 **Debug 145/145**（39 项计时、反馈与音频，106 项整理、校验及传输），**Release 96/96**（选取直接影响的子集）。计时与 24 小时边界使用注入时间。Windows Node.js 24.16.0 的 `node --test server/relay.test.mjs` **26/26**。
- WSL 默认回环连接超时。切到无外网的独立回环后，第一次临时驱动在切换 A 时引用了旧模型，C 三步已通过，A 单独补测。修正驱动后完整复核四次请求，**C 2800 ms → 2829 ms 采纳，0 ms → 6 ms 保留手改，8000 ms → 2900 ms 回退，A 5000 ms → 2900 ms 回退**。结束页及 C 重启后原话、两栏保留。以上只测到 App 终态，未测 `localVisible`。真实模型调用为 0。
- SwiftUI、App、XCTest 已做 iOS 模拟器目标语法解析，另对 Domain 和 RestCopy 做 Swift 类型检查。`bash -n` 已查两个验收脚本。**未在本机运行 Xcode 编译、模拟器 UI、通知横幅、真实耳机或学生试用。** 无需等真机，优先关注模拟器滚轮、最大字号、菜单与键盘可达性和 R8 回退可见时间。

```sh
swift test --package-path app --filter 'RestDraftTests|RestSessionTests|RestViewModelTests|FeedbackHistoryTests|GuideScriptTests|AudioRoutePolicyTests'
swift test --package-path app --filter 'AssistanceFlowTests|DeepSeekFlowTests|RelayTransportTests|PreviewAssistantTests|SuggestionReviewTests|ValidationRegressionTests'
swift test --package-path app -c release --filter 'RestDraftTests|RestSessionTests|RestViewModelTests|FeedbackHistoryTests|GuideScriptTests|AudioRoutePolicyTests|AssistanceFlowTests|DeepSeekFlowTests|RelayTransportTests'
git diff --check
```

## 历史交接与证据

以下保留改版前的轮次、旧入口和当时的复测安排。当前交付按上面的 v1.2 流程执行。

**第七轮 Mac 轻量回归**　版本为 `main` 的 `4a7628a`。同济网关 `DeepSeek-V4.1-Flash` 真实发送 **6/6 有效**，其中 A/E **4/4**。代理拒绝、App 拒绝、上游超时均为 0 次。**真实异常回退未触发（0/0）**。

**90% 目标仍待正式验证。** 最近一次完整验收是第六轮 `f72cc56` 的 **40/50（80%）**。第七轮只有 3 种不同的发送内容，集中检查 A/E，未覆盖 F。两轮分开统计，不能用 6/6 推算整体有效率。正式门槛仍为十批有任务首次有效 ≥45/50。

**当时的验证安排**　在 Mac 仓库根目录运行 `bash server/test-fallback.sh`，只跑[两个增量 UI 用例](DEEPSEEK.md#延迟与手改卡增量测试)。R8 实际中断情况见上。正式判断 90% 时再跑十批验收。

## 第七轮后开发与本地验证

- **保持 A/E 修复。** 第七轮没有可复现的代理校验失败。提示词、代理校验、连接复用、App 语义校验及本机历史排序均保留。未新增真实调用，没有新增有效率数据。
- **为显示留出时间。** 第六轮两次受控回退晚了 57、69 毫秒。现在从处理「仅本次发送」起，线上准备、请求和复核共用 2900 毫秒，3 秒内给调度和显示预留 100 毫秒。最后 100 毫秒才复核完成的回复会被舍弃。代理仍限 2.8 秒，URLSession 仍限 3 秒，不重试。改口发送和回退时确认页滚回顶部，编辑弹层遮挡时暂停可见计时的上报。
- **等待中操作。** 已复现并修复本机模拟中 C 从 5 分钟改为 1 分钟且禁止离座后立即跳过、开始、只计时或改条件仍使用旧设置的问题。取消线上授权保留输入，发送后清空。增加手改两栏、`preservedManual`、超时、拒绝、跳过后迟到回复及结束页恢复检查。
- **Windows / WSL 增量结果。** Swift 6.0.3 Debug 96/96、Release 49/49，Node.js 24.16.0 代理与计时 34/34。默认 A 回环通过。隔离回环下，最新一次 C 延迟 2800 毫秒在 2820 毫秒采纳，手改后首次改口在 7 毫秒记 `preservedManual`。A 延迟 5 秒、C 再改口延迟 8 秒均在 2900 毫秒记 `clientDeadline`，C 结束页重载仍保留 1 分钟、原话和两栏。这里测的是终态。SwiftUI 仅做语法检查，Xcode 编译、模拟器 `localVisible`、截图和真机均待测。

## 第七轮轻量回归

本轮约 18 分钟（上海时间 00:40–00:58）。同一代理进程下，00:48:15–00:54:04 逐次授权发送 6 次，未追加或重试。以下结果已按编号核对代理、App 终态、首屏和编辑页两栏。表中数字周围的空格按 `反馈.md` 排版。

| 场景与顺序 | 首次有效 | 确认页与返回卡 | 代理 / App 耗时（ms，按编号） |
| --- | --- | --- | --- |
| Q01-A、Q06-A | 2/2 | 首推原位静休。进度「接口有 10 条」，下一步「看看筛完剩几条」，未猜测筛选结果 | 429 / 544、413 / 487 |
| Q02-E、Q05-E | 2/2 | 两栏与 A 相同。首推看向远处，引用本机反馈「恢复了些」。两次点「这里看不到远处」后均切回原位静休 | 439 / 519、677 / 765 |
| Q03-B | 1/1 | 首推原位静休。保留否定「还没看接口」和下一步「先检查请求」，未出现 `noFeasiblePlan` | 386 / 468 |
| Q04-C | 1/1 | 课间 5 分钟，静音、附近走走。进度留空，下一步「接着看教材第 42 页图 3 下面那段」 | 420 / 510 |

- **A/E 修复初验通过。** 第六轮主组 A/E 为 14/20。[新版提示词](../server/contract.mjs)列明候选方案，把 `movement=stay` 与方案 `quiet` 分开，用物品无人照看和核对数量的示例处理 A/E，另列听引导意愿。四次授权内容相同，均保留图书馆、3 分钟、静音和不离座限制。E 的差异来自本机历史排序，历史不随留言发送。小样本未复现旧问题，尚未单独验证各项改动的贡献。
- **代理拒绝未复现。** 第六轮主组有 7 次 `relay.plans`、2 次 `relay.conditions`，另有 1 次 B 在 App 找不到可行方案。新版 [replyProblem](../server/contract.mjs) 和[代理](../server/relay.mjs)保留顶层错误码，新增 6 种候选、7 种条件[匿名子码](DEEPSEEK.md#代理校验子码)，只记首个问题的 `issue` 和 `detail`，仍向 App 返回通用 502。子码分支已通过 Node 单测。第七轮没有真实拒绝样本，无法确定高频子码或反推第六轮的具体错值。
- **耗时与覆盖范围。** 6 次均为 `ok`、`last=checked` → `acceptedCard`，未丢弃可选理由。新建和复用连接各 3 次。代理 `totalMs` 的 p50/p95 为 **420/677 ms**，App 内部 `send→terminal` 为 **510/765 ms**。按最近秩计算，6 次的 p95 即最大值。单时段未见超时，跨日稳定性未测。C 只测首次，未实发改口、D、F、V3 和 READ，也未重跑离线 G。

## 先读什么

1. [PRD 第 3–5 节](PRD.md)定义首页、建议确认、休息中、休息结束四页的交互，以及 AI 可以做的事。第 7 节用于验收。
2. [样本 A–G](../samples/Recess-演示样本.json)给出虚构输入和期望行为。按改动选样本。G 用于检查离线体验，A、B 用于对照任务进度的肯定与否定，E 用于核对本机排序。
3. [课程要求](Research/要求.md)规定单人完成、健康方向的演示闭环、样本与实际案例，以及至少三项技术要求。需要回看选题依据时读[调研索引](Research/README.md)。

**已确定**　目标为 iOS。在 Windows 上编写代码，通过[私有 GitHub 仓库](https://github.com/LZK-OMA/Recess)同步，在 Mac 上用 Xcode 构建和测试。工作目录是仓库根目录 `Recess/`，应用工程放在 `app/`。

**技术选型**　Swift、SwiftUI、轻量 MVVM，最低 iOS 18.0，使用 Xcode 16+ 和 iPhone 16 Pro 模拟器。单次休息与可选反馈只需要一个可原子替换的 Codable 快照，存储在本机 Application Support 下并排除系统备份。提醒开关使用 UserDefaults。工程使用文件夹同步，无需手动逐个添加 Swift 文件。[Xcode 工程](../app/Recess.xcodeproj)使用共享方案 `Recess`，[运行与测试命令](../README.md#运行离线版)见 README。

## Mac 验收与证据

**第六、七轮环境**　macOS 15.5（Apple M2 Max）、Xcode 16.0、Swift 6.0.2、Node.js 24.22.3、iPhone 16 Pro 模拟器（iOS 18.0）。日常功能和联调只用这款模拟器。旧版本对照取自各轮存档。

| 版本 | 自动化与构建 | 实测范围 |
| --- | --- | --- |
| 第一轮 `b00938f` | SwiftPM Debug、Release 各 49/49，Xcode 49 单测 + 4 UI 通过 | 离线版、本机规则、手动返回卡和计时恢复。此时尚无 Node 代理 |
| 第二轮初测 `e6fe88b` | Node 9/9，SwiftPM Debug、Release 各 70/70，Xcode 70 单测 + 5 UI 通过 | 逐次授权、模拟异常、通知、小屏与大字号。误用同济密钥请求官方接口，返回 HTTP 401 |
| 第二轮最终版 `2480040` | Node 19/19，SwiftPM Debug、Release 各 70/70，Xcode 75/75（70 单测 + 5 UI）。模拟器 Debug、Release 构建及模拟通信通过 | 默认切至同济网关，重测真实 A–F、5 条补充输入、改口、个性化和 G 的完整 60 秒。官方直连未用对应密钥复测 |
| 第三轮 `371f4ca` | Node 22/22，SwiftPM Debug、Release 各 89/89，Xcode 94/94（89 单测 + 5 UI）。模拟器两种构建及无密钥 HTTP 往返通过 | 真实调用 45 次，核对匿名诊断与页面语义。另测模拟异常、改口、误放行和离线 G |
| 第四轮 `aa2a78a` | Node 24/24，SwiftPM Debug、Release 各 104/104，Xcode 109/109（104 单测 + 5 UI）。模拟器两种构建及无密钥 HTTP 往返通过 | 真实调用 104 次（预定 96 次、追加 8 次）。受控及离线场景 80/80 符合预期，含正常对照 |
| 第五轮 `a620cf9` | Node 34/34，SwiftPM Debug、Release 各 115/115，Xcode 120/120（115 单测 + 5 UI）。模拟器两种构建及无密钥 HTTP 往返通过 | App 真实发送 105 次（预定 96 次、追加 EX 9 次），另测独立等待窗口 18 次、受控异常 29 项、正常对照 17 项和离线 G |
| 第六轮 `f72cc56` | Node 43/43，SwiftPM Debug、Release 各 122/122，Xcode 127/127（122 单测 + 5 UI）。模拟器两种构建成功，无源码警告，样本 A 无密钥回环通过 | 真实 App 发送 140 次，另有独立探测 18 次、受控记录 68 条、离线 G、切换器和大字号首页检查 |
| **第七轮 `4a7628a`** | **Node 46/46，SwiftPM Debug 定向 66/66**（DeepSeekFlowTests 27、SuggestionReviewTests 17、ValidationRegressionTests 22）。Xcode Debug 增量构建一次成功，无源码警告 | 轻量回归 A、E、B、C、E、A 共 6 次。未跑全套 UI、Release、真机、独立探测或延迟模拟 |

SwiftPM 与 Xcode 重用核心单测，不能相加。第六轮的 ValidationRegressionTests 20 项、SuggestionReviewTests 15 项、DeepSeekFlowTests 25 项、RelayTransportTests 8 项均通过，已包含在上表。第二轮已核对模拟器 HTTP 例外仅限 `127.0.0.1`。

**证据位置**　以下路径相对 Windows 仓库根目录 `Recess/`，文件在仓库外。第二轮目录名沿用初测提交，最终版日志以 `2480040-` 开头。

- **第七轮**　`../测试/prompt-R7.md` 和 `../测试/Recess-Test-R7-fast-4a7628a-YpERii.zip`。压缩包根目录的 `反馈.md` 和 `quick.jsonl` 对应 `relay.log` 第 5–10 行、`app.log`、`errors.log` 及 `screenshots/real/` 的 31 张截图。计时见 `relay-summary.txt`、`app-summary.txt`，自动化见 `automated-summary.txt` 和 `logs/`。六条轻量记录用[日志汇总](#复测入口)复核。
- **第六轮**　测试要求见 `../测试/prompt-R6.md`。当前 Windows 解压目录有两层同名文件夹，在仓库根目录执行下列只读命令。其他机器传入包含 `反馈.md` 和 `results/` 的内层目录。

  ```sh
  node server/audit.mjs "../测试/Recess-Test-R6-f72cc56/Recess-Test-R6-f72cc56"
  ```

  先看 `results/audit.txt`、`results/comparison.csv`、`results/timing-summary.csv` 和 `results/automated-summary.txt`。按用例 ID 关联 `results/real-observations.jsonl`、`logs/diagnostics/S*-{relay,errors,app}.log` 与 `screenshots/real/`。独立探测查 `logs/probe/`，受控场景查 `results/mock-observations.jsonl`、`logs/fallback/` 和 `screenshots/fallback/`。报告与原始证据的差异见[第六轮证据校正](#第六轮证据校正)。
- **第五轮** `../测试/Recess-Test-R5-a620cf9/`，测试要求见 `../测试/prompt-R5.md`。从 `反馈.md`、`results/plan.json`、`results/real-observations.jsonl` 和 `results/timing-summary.csv` 开始。逐条核对 `results/raw-attempts.jsonl`、`logs/diagnostics/` 下 S1 至 S3 各段的 `*-relay.log`、`*-app.log` 与 `screenshots/real/`。受控场景查 `results/mock-observations.jsonl`、`logs/fallback/`、`screenshots/fallback/`。汇总有误处见[第五轮证据校正](#第五轮证据校正)。
- **第四轮** `../测试/Recess-Test-R4-aa2a78a/`，测试要求见 `../测试/prompt.md`。按用例 ID 对照 `反馈.md`、`results/real-observations.jsonl`、`logs/diagnostics/screens.jsonl` 和 `screenshots/{real,regression,fallback}/`。104 条发送记录与 `logs/diagnostics/real-app.log` 逐条吻合。
- **第三轮** `../测试/Recess-Test-R3-371f4ca/`。同样从 `反馈.md`、`results/` 和 `screenshots/` 查证。45 次真实记录对应 `logs/diagnostics/app-console.log` 的前 45 个终态码。`R1-`、`R2-` 指第三轮内的两批标准样本，`R1-C` 补记在文件末尾。
- **第二轮** `../测试/Recess-Test-e6fe88b/` 下的 `反馈.md`、`results/real-summary.json`、`results/real-observations.jsonl`、`screenshots/` 和 `logs/`。逐条记录首行为旧版官方接口失败，第 2–18 行对应同济网关。
- 第一轮 `../测试/recess-test-b00938f/` 下的 `反馈.md` 和 `test-evidence/`。完整手动返回卡复测过程见该轮截图 47–65。

## DeepSeek 实际调用效果

以下表格回顾第二至六轮的标准样本和扩展测试。第七轮结果见[轻量回归](#第七轮轻量回归)，不并入历史分母。

**主指标看有学习任务的首次有效结果。** 每批 A、B、C、E、F 各取第一次尝试。App 采纳后，进度、下一步、时长、离座、声音和确认页首选方案均符合样本才计有效。拒绝和超时留在分母。D 无任务，只计入 A–F 采纳率。改口、重试、扩展和模拟结果不补分。

| 指标 | 第二轮 `2480040` | 第三轮 `371f4ca` | 第四轮 `aa2a78a` | 第五轮 `a620cf9` | 第六轮 `f72cc56` |
| --- | --- | --- | --- | --- | --- |
| **有任务首次有效率** | 3/5（60%） | 8/10（80%） | 34/50（68%） | 42/50（84%） | **40/50（80%）** |
| A–F 首次采纳率，含 D | 4/6（66.7%） | 11/12（91.7%） | 42/60（70%） | 52/60（86.7%） | 50/60（83.3%） |
| G1–G5 采纳且符合预期 | 2/5 | 5/5 | 7/10 | 10/10 | 9/10 |
| 混合样本采纳率 | 10/17（58.8%） | 34/45（75.6%） | 64/96（66.7%） | 85/96（88.5%） | 84/97（86.6%） |
| 混合样本上游超时 | 1/17 | 2/45 | 29/96 | 7/96 | 0/97 |

第四至六轮混合样本取固定 89 次和实际发送的标准 C 改口，第二、三轮构成不同。第六轮 10 个改口槽位中 8 次发送，另外 2 次前置未成立。下表各行是逐步扩大的统计范围，不相加。

| 第六轮统计范围 | 代理通过 | 代理校验失败 | App 校验拒绝 | App 采纳 |
| --- | ---: | ---: | ---: | ---: |
| 有任务首次 50 次 | 41 | 9 | 1 | **40** |
| 含 D 首次 60 次 | 51 | 9 | 1 | 50 |
| 固定 89 次 | 78 | 11 | 2 | 76 |
| 加 8 次 C 改口，共 97 次 | 86 | 11 | 2 | 84 |
| 再加 EX 9 次，共 106 次 | 95 | 11 | 3 | 92 |
| 含专项对照和 V8R1 的全部 140 次 | 125 | 15 | 5 | 120 |

120 次采纳含 `acceptedCard` 99 次、`acceptedNoTask` 13 次、`preservedManual` 8 次。后两类不能计为模型生成学习卡。V8 首次条件设置有误，仍保留在采纳数中。独立探测和本地模拟均另计。

### 主组失分与代理校验

**有效率下降 4 个百分点。** 第五轮损失 6 次上游超时和 2 次 C 进度拒绝。第六轮这两类失分均未复现，但新增 9 次代理校验失败和 1 次客户端无可行方案，净少 2 次有效结果。十批有效数依次为 **2、4、4、4、4、5、4、4、4、5**，每批分母为 5。前两批 6/10，低于第五轮 9/10。

| 样本 | 第五轮 | 第六轮 | 第六轮失分 ID 与原因 |
| --- | ---: | ---: | --- |
| A | 10/10 | 7/10 | `B01-A`、`B05-A`、`B08-A` 均为 `relay.plans` |
| B | 8/10 | 9/10 | `B03-B` 代理通过，App 报 `rejected.noFeasiblePlan` |
| C | 7/10 | 8/10 | `B04-C`、`B07-C` 均为 `relay.plans` |
| E | 9/10 | 7/10 | `B01-E`、`B02-E` 为 `relay.plans`，`B09-E` 为 `relay.conditions` |
| F | 8/10 | 9/10 | `B01-F` 为 `relay.conditions` |

**第六轮失分集中在 A/E 共用的留言。** 两者合计 19/20 → 14/20，B/C/F 合计 23/30 → 26/30。如果后者保持 26/30，A/E 恢复到 19/20，合计恰好 45/50。计入 AX、手选状态的 REP 和连接间隔对照 GAP 后，同一原话共 43 次，31 次采纳、10 次 `relay.plans`、1 次 `relay.conditions`、1 次 `progress.missing`。全轮 12 次 `relay.plans` 中有 10 次来自这条原话，其余 2 次来自 C。追加组仅用于定位。

**已确认的失败位置。** 主组 9 次代理失败中，7 次候选方案错误、2 次条件错误。全部 140 次中两类分别为 12 次和 3 次，占 20 次失败的 75%。15 次均已收到模型回复，`outcome=failed`、`last=checked`，由[本地代理](../server/relay.mjs)返回 HTTP 502，App 记录 `relayFailure`。同一请求只计一次。

- [replyIssue](../server/contract.mjs) 对 `plans` 检查数组、非空、数量上限、去重和枚举值。提示词要求选 1–2 项，校验上限为 5，不能从错误码断定候选超过 2 项。`conditions` 检查 `need`、`movement`、`wantsGuide`、`minutes` 的枚举或类型。第六轮日志没有字段级子码，未保存模型原文。
- 与第五轮相比，以上校验规则未变。第六轮缩短提示词，每次按留言选择一个示例。当时 A/E 的数量示例包含听引导意愿，与「想出去走走，可电脑没人看」的限制不同。无法确认示例选择是否导致这次退步。B 的失败发生在 [App 筛选可行方案](../app/Recess/Domain/Assistance.swift) 时，需与代理拒绝分开统计。

### 上游超时改善与证据边界

| 观测指标 | 第四轮 | 第五轮 | 第六轮 |
| --- | --- | --- | --- |
| 主组上游超时 | 15/50（30%） | 6/50（12%） | **0/50** |
| 固定组上游超时 | 28/89 | 7/89 | 0/89 |
| 预定组最长连续超时 | 10 次 | 2 次 | 0 次 |
| 主组连接复用 | 未记录 | 0/50 | 39/50（78%） |
| 全部 App 连接复用 | 未记录 | 3/105（2.9%） | 116/140（82.9%） |

**实际 App 调用。** S1、S2、S3 分别 0/46、0/44、0/50 超时，未见 `clientDeadline` 或 `transportTimeout`。主组从请求写出到响应头到达的 p50/p95 由 629/1020 ms 降至 512/934 ms。第五轮只有 44 次收到响应头，第六轮 50 次均收到，含 9 次后续校验失败。

**复用已生效，因果待验证。** [连接池](../server/provider.mjs)空闲上限从 25 秒延至 60 秒。实际间隔 ≤25 秒的 7 次、>25 至 60 秒的 106 次全部复用，>60 秒的 24 次全部新建，另 3 次首请求复用了启动检查连接。新建和复用均无超时。三段均在同日 20:00–21:51 完成，主组 11 次新建中有 10 次是 E。时段与样本构成会影响比较，不能断言复用消除了超时。

**独立探测仍有风险。** 第五轮 18/18 通过，第六轮 11/18 通过、6 次超时、1 次 `relay.plans`。3、5、8 秒窗口分别超时 1/6、2/6、3/6。6 次均停在 `last=sent`，截止前未收到响应头，无法确定之后是否返回或是哪一环慢。没有超过 3 秒才成功的记录。探测单列，当前无依据放宽产品截止时间。

## 第五轮问题复核

| 场景 | 第六轮结果与判断 |
| --- | --- |
| C 首次 | **7/10 → 8/10**，未达 9/10 的诊断目标。通过代理的 8 次均为 5 分钟附近走走、静音、进度为空、下一步完整保留「接着看教材第 42 页图 3 下面那段」。另两次在代理被拒，无法评判卡片语义。第五轮标准 C 首次及改口的 4 次进度拒绝均未复现 |
| C 手改后改口 | 首推舒展由 5/7 升至 **8/8**。`B04-C-1M`、`B07-C-1M` 前置失败未发。8 次取消均无新增请求，再授权后均为 `preservedManual`，保留 1 分钟、不离座、静音、手改位置和原话。换项均为舒展 → 静休 → 看远 → 舒展。7/8 有计时、结束和展开原话证据，`B02-C-1M` 因驱动未找到开始按钮缺后续证据 |
| C 不手改的对照 | `AUTO-S1/S2/S3-C` 首次与更正后各 **3/3** 正确，阅读位置未丢，进度仍空，「只剩一分钟」未写入卡片。此组可直接检查自动提取，手改组主要验证用户编辑保护 |
| 已有第 41 页阅读事实 | READ 组 **7/9** 正确，含否定的 3 次均保留。`READ-S1-1` 报 `progress.partialClause`，`READ-S3-2` 报 `relay.conditions`。仍须同时保留已知进度和第 42 页的未来动作 |
| V3 意图截断 | 同口径从 3/4 升至 **4/4**（正式 1 次和 EX 3 次），加测 6/6，合计 **10/10**。均仅有下一步「我打算找出共 6 页的附录」。模拟删主语、意图或宾语仍被拦截。第五轮截断在本轮未复现，保留回归 |
| 其他语义和权限 | `G5-1`、`EX-S2-V2` 均报 `action.partialClause`，`GAP-S2-0` 报 `progress.missing`。D 10/10 正确识别无任务。F 的 9 次采纳均首推引导，换项可静休。E 与 REP-E 合计 10/13 采纳并显示本机历史理由，另 3 次回退。本轮真实 `reasonDropped=true` 为 0，清除失实引文仅有受控证据 |

## 授权与异常回退

**第七轮真实回退未触发（完整回退数 / 实际失败数为 0/0）。** 六次均经「仅本次发送」后采纳，没有 `localVisible` 样本，无法计算回退成功率或验证 3 秒可见。E 点「这里看不到远处」属于用户主动换项，不计作异常回退。

**第七轮已验证的保护来自单测。** [DeepSeekFlowTests](../app/RecessTests/DeepSeekFlowTests.swift) 覆盖 B 无可行方案时原话保留到结束页、改口超时或进度错误时保留手改卡、预算耗尽不发请求、迟到回复不能覆盖本机操作或超时结果。[App 截止任务](../app/Recess/Domain/RestViewModel.swift) 已把唤醒容差设为零，仍需在模拟器复测真实渲染时间。以下是第六轮的界面证据。

**第六轮 20/20 次真实失败均完整回退。** 15 次 `relayFailure`、2 次 `progressMismatch`、2 次 `actionMismatch`、1 次 `noFeasiblePlan` 均切到原位静休，确认页保留原话，实际开始计时、提前结束，结束页直接显示完整原话。第五轮 13/13 有确认页证据，2/13 有计时和结束页证据，未展开原话。第六轮 20 次真实失败均未涉及手改卡或上游超时，这两类仍需受控验证。

**按 App 处理「仅本次发送」起算。** 第六轮 140 次真实发送至终态 p50/p95 为 575/996 ms。20 次回退至 `localVisible` 为 608/945 ms，最大 987 ms。该事件需 App 在前台、授权页已关闭且方案标题至少一半可见。外部自动化点击、App 内部终态与页面可见时间分开统计。

| 第六轮受控或离线检查 | 已验证与缺口 |
| --- | --- |
| 服务与输入 | 68 条 mock 记录中，指定负例 35/35 的终态和子码、正例 16/16 的采纳与首选符合预期。覆盖断开、无监听、401/429/500/502/504、格式及大小错误等。超长请求在发送前拦截。取消、仅本机、帮我选个方式和只计时未见新增请求 |
| 3 秒体验 | 直连 mock 延迟 2、2.5、2.8 秒均采纳。延迟 5、8 秒均触发 `clientDeadline`，终态分别为 3036、3050 ms，**页面可见分别为 3057、3069 ms**，超过 [PRD 第 5 节](PRD.md) 目标 57、69 ms。见 `logs/fallback/app-console.log` 第 320–330 行。连接在模拟回复写回前已关闭，未验证迟到数据实际送达后的处理 |
| 2 分钟改口 | 6 路中仅 3 条「仅在本机使用」走到重选 3 分钟并再授权。C 不能离座、C 不想活动、F 禁声均未发送 2 分钟改口。拒绝活动的 `M-C2-2min-decline-reauth` 首次报 `needMismatch`，复测才采纳静休。三条「仅本次发送」路径未实测，六路均需补候选遍历及结束页保护 |
| 等待与手改卡 | 本轮受控记录未出现 `preservedManual`。失败时手改卡保护、旧回调隔离及等待中用户操作主要有 [DeepSeekFlowTests](../app/RecessTests/DeepSeekFlowTests.swift) 覆盖，尚缺本轮界面实测 |
| 离线 G | 停代理后完成 1 分钟休息和延长 1 分钟，切后台恢复、两次自动结束、原话、接着学与重启清除均正常。真实断网待测 |

### 第六轮证据校正

- **旧脚本显示 139/140，新版分列计划内 139/139、计划外 1/1。** 141 个计划槽位中 2 个改口未发，另有 1 次计划外补测 `V8R1`。V8 首次授权页声音为「未指定」，驱动未选中静音，产生唯一的采纳后语义错误标记。补测明确选择静音后为静休 → 看远 → 静休。补测的代理和 App 终态可对齐，未计入脚本的计划内匹配数。十批顺序正确，截图引用缺失为 0，主组成绩不受影响。
- **诊断边界。** `READ-S1-1` 的子码来自 [PreviewAssistant.verifiedCard](../app/Recess/Domain/PreviewAssistant.swift) 的完整分句检查，发生在新增阅读事实分支之前。不能据此认定新增分支误拒或还原模型缺了哪些字。
- **实验与报告。** 测试包 `scripts/run-probe.py` 通过伪终端循环发送预排命令，`scripts/build-probe.py` 从计划回填 `actualCommand`。原始 `timeoutMs` 和结果可复算，实际逐次授权、样本和时段配对缺乏独立记录。部分回退汇总使用固定值，复核以原始日志、逐条断言和实际界面为准。

### 第五轮证据校正

以下校正依据仓库外原始记录，未改动测试包。主指标和上游超时数不受影响。

- **独立实验。** `scripts/build-results.py` 将 S1 顺序套给 S2、S3，`results/probe-observations.jsonl` 有 12/18 条窗口标签错误。按 `logs/probe/S*-probe.log` 的 `[relay.timing]` 字段 `timeoutMs` 重分组，每组 6 次。3、5、8 秒组 p50/p95 依次为 **617/919、816/1686、517/643 ms**，没有超过 3 秒才成功的请求。
- **计数。** `scripts/build-results.py` 中跨轮对照含写死数值，`scripts/build-fallback.py` 直接用预期项数填入通过数。复核应按 ID 比对实际终态、页面和请求增量。第四轮自动化规模、连续超时归属和 C 首次失败数以上文复算为准。
- **截图。** `反馈.md` 漏记 `screenshots/real/B08-C-1M-resting.png` 和 `B08-C-1M-end.png`。`B02–B06` 五次改口引用的 10 张计时及结束页图片缺失，不能据此认定全流程通过。

## 下一阶段优化

1. **P1 · Mac 复测 3 秒内能否看到本地方案。** 用[本机延迟脚本](../server/test-fallback.sh)对照第六轮的 3057、3069 ms，记录 `send→terminal`、`terminal→localVisible`、`send→localVisible`。最后一项才用于判断 3 秒可见。若仍超时，按阶段查截止调度、授权页关闭和渲染。同时核对 2.8 秒正常对照仍可采纳。保留 60 秒空闲连接上限、代理 2.8 秒和 App 3 秒预算。
2. **P1 · 保护等待中的操作和手改卡。** 选一条手改后改口超时或被拒的路径，核对原话、手改两栏、最新限制直到结束页。按改动补跳过、直接休息、只计时、改条件、删除、连点、切后台或另开休息，确认无重复请求，迟到回复不覆盖新状态。重点补第六轮缺失的 `preservedManual` 和界面证据。
3. **P2 · 保留 A/E 修复，按失败证据再调整。** 若再次拒绝，先区分代理 `issue/detail`、App `noFeasiblePlan`、语义拒绝和上游超时。相同问题重复出现再用虚构输入补最小回归。保留数量、否定、阅读位置、V3 完整分句和手动限制校验，不为提高采纳率放宽规则。无新失败时继续推进[真机和界面待测项](#后续待测)。
4. **P3 · 跟踪运行时警告。** 第七轮 `app.log` 第 7、13、25、31 行出现 `invalid mode 'kCFRunLoopCommonModes' provided to CFRunLoopRunSpecific`，第六轮也有同类记录。四次均在发送至终态区间之外，未见影响本轮结果。来源未定，如能稳定复现，在 Xcode 对 `_CFRunLoopError_RunCalledWithInvalidMode` 加符号断点查看调用栈。

## 后续轻量测试策略

**日常默认只测改动及直接影响。** 先定范围和停止条件。以下次数用于控制测试时长，使用学校免费额度时无需设 20 次上限。测试包或联调说明中的十批建议只用于正式验收。

| 变更或目标 | 建议最小范围 |
| --- | --- |
| 文档、纯本地 UI、计时或回退 | 相关静态检查、定向单测或模拟器操作，默认 0 次真实发送。异常优先用本地 mock 复现 |
| 需要确认真实 App 与代理联通 | 按受影响样本预定 3–6 次，含已知正常对照。若只需复查本轮问题，直接复用下面的 6 次 |
| 提示词、校验或排序有较大变化 | 建议预定 6–12 次，优先覆盖改动和邻近反例。只在相关时加入 F、改口、V3 等。未测项单列 |

**复用第七轮时，按 Q01-A → Q02-E → Q03-B → Q04-C → Q05-E → Q06-A，六次即停。** 同一代理进程，不预热、不刻意等待。每次新开休息，按[样本](../samples/Recess-演示样本.json)填虚构留言，状态、离座、声音都不手选。仅 E 在每次测试前清空测试历史、开启个性化，用「图书馆、脑子累、3 分钟、空留言」离线记录原位静休「更累」、看向远处「恢复了些」，每次结束后点「接着学」。新开 E，核对发送清单与 A 相同。取证后点「这里看不到远处」，再清空历史并关闭个性化。准备失败单记环境问题。

- **每次都记首次结果。** 首个 A/E 各留一张授权页。先截首次稳定确认页，再打开「编辑返回卡」核对两栏并取消。成功项可直接返回。代理通过、App 采纳、语义和首选均正确才计有效。采纳后内容错误单列，失败不重发、不补分。
- **失败时走完流程。** 核对原位静休、完整原话及已有手改卡，实际开始、提前结束，在结束页再次查看原话，保留三页证据。报告「完整回退数 / 实际失败数」，无失败写「0/0，未触发」。模拟和单测结果分列。
- **交付短报告。** `反馈.md` 首页列提交号、环境、逐条结果、耗时、异常及未测项。`quick.jsonl` 按 ID 保存实际条件、代理原始计时行和物理行号、App 终态、两栏、首选、回退和截图路径。连同日志、摘要、必要截图打包到仓库外。只测不改代码。

### 正式验收和专项实验

- **需要判断 90% 时**，按 [Mac 验收清单](DEEPSEEK.md#mac-验收清单)预登记十批，奇数批 A→F、偶数批 F→A。A/B/C/E/F 首次有效 ≥45/50 才达标。另报前两批是否 ≥9/10、含 D 采纳数 /60、采纳后错误和完整回退率。A/E ≥19/20、C ≥9/10、主组代理拒绝 ≤3 次仅供定位。标准 A/E 与 AX、REP、GAP 分开。完整包按[复算测试包](DEEPSEEK.md#复算测试包)审计，`server/audit.mjs` 不适用于六条 `quick.jsonl`。
- **需要定位重复拒绝或跨日超时时**，再安排[提示词对照](DEEPSEEK.md#提示词对照)或[分段耗时与独立实验](DEEPSEEK.md#分段耗时与独立实验)。前者比较 R6、仅改规则、仅改示例和现版。后者按实际 `gap`、`connection`、时段和超时阶段分组。独立 `--probe` 每次单独确认，保留 `probe.command`、`probe.sentAt`、`timeoutMs` 与原始行号，独立结果不计入 App 成绩。

## 复测入口

**Mac 增量检查。** 核对目标提交，App 与代理使用同一版。Xcode 16+、Node.js 22+、iPhone 16 Pro 模拟器（iOS 18.0+）。复用构建缓存。下面是第七轮的[无密钥检查](DEEPSEEK.md#无密钥验证)子集，后续按改动选用。`audit.test.mjs` 是脚本单测。

```sh
git status --short --branch
git rev-parse HEAD
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
node --test server/relay.test.mjs server/probe.test.mjs server/summarize.test.mjs server/audit.test.mjs
swift test --package-path app --filter 'DeepSeekFlowTests|SuggestionReviewTests|ValidationRegressionTests'
```

**需要真实联调时**，增量构建一次 Debug，停旧代理，在 Mac 的 Bash 或 Zsh 终端从仓库根目录运行以下命令。只用同济 `agi.tongji.edu.cn` 的 `DeepSeek-V4.1-Flash`。通过安全环境变量 `TONGJI_API_KEY` 或脚本隐藏输入提供密钥，缺凭据时只做无密钥部分。

```bash
OUT=$(mktemp -d "$(dirname "$PWD")/Recess-Test-fast-XXXXXX") || exit 1
printf '%s\n' "$OUT"
bash server/start.sh --check 2> >(tee "$OUT/errors.log" >&2) | tee "$OUT/relay.log"
```

确认平台、模型和 `127.0.0.1:8787` 后，在 Debug 模拟器将「设置 → 开发预览 → 留言整理」设为「仅保留原话」。逐次核对「用 DeepSeek 整理 → 查看发送清单 → 仅本次发送」，串行执行，禁止自动授权、重发。结束后按 Control-C 停代理。

**日志汇总。** 从第一条起按 [Debug 排查](DEEPSEEK.md#debug-排查)保存 Xcode 的 `[Recess.ai]`、`[Recess.review]` 和 `[Recess.timing]` 至同目录 `app.log`，一行一事件。与 `[relay.timing]` 对齐，每次只计一个终态。在同一终端分别汇总。

```sh
node server/summarize.mjs < "$OUT/relay.log" > "$OUT/relay-summary.txt"
node server/summarize.mjs < "$OUT/app.log" > "$OUT/app-summary.txt"
```

- **密钥处理**　第三轮同济密钥曾出现在 Mac 终端回滚、历史和工作区 `api.md`。第六轮仍使用该文件，第七轮报告称另获同意后读取。该次例外不沿用，后续默认不读取明文文件。旧密钥轮换和副本清理尚未确认，建议撤销仍有效的旧密钥（含第二轮误发给官方接口的密钥）并清除明文副本。诊断不记录密钥、请求头、留言或模型原文。分享材料排除含错误正文和请求标识的旧 `deepseek-diagnostic*.log`。
- **离线 G**　图书馆、1 分钟，输入「别开声音。回来核对表格第二列。」选「帮我选个方式」，检查原位静休、逐字保留、后台计时和退出清除。手动整理后可查看原话，清空两栏恢复原话，改原话清除旧卡，删除后重启不恢复。Debug 的「本机规则模拟」可离线复测 A–F，重启恢复默认。

## 后续待测

1. **真机音频**　真机隐藏 DeepSeek 入口。留言留空，选 3 或 5 分钟，从「静音」菜单选听引导。新版 [AudioRoutePolicy](../app/Recess/Domain/AudioRoutePolicy.swift) 要求蓝牙每次播放或继续前确认设备名，音箱或不确定时选「保持静音」。复核有线播放、切换设备使旧确认失效、断开或切后台停声且不外放、计时继续、到点及延长不续播。
2. **真机锁屏与真实断网**　常规启动，允许、拒绝和关闭提醒分别验证。锁屏跨过到点后直接进入结束页，开启提醒时只收到一次「休息时间到了」，不含留言。提前结束撤销提醒，延长只提醒一次。模拟器横幅已在 `e6fe88b` 验证。另用可独立断网的设备完整跑 G 和无权限「只计时」。
3. **改口与版本对照**　C 不能离座、C 不愿活动、F 禁声的 2 分钟改口分别验证仅本机和确认发送。六路都应先重选且无改口请求，重选 3 分钟再授权后检查限制、换项和结束页原话。另在手改卡后测改口超时、拒绝和等待中直接开始。第六轮 Release 模拟器已通过构建，第七轮仅构建 Debug。Release 真实调用待测，按界面与代理事件判定。
4. **隐私与界面**　第六轮模拟器切换器截图未见留言。最大辅助字号只确认首页时长选项和滚动后的本地按钮可见。按 [HomeView](../app/Recess/Features/HomeView.swift) 的显示条件，关闭本机规则模拟、选时长、填虚构留言，再核对 DeepSeek 入口、授权页操作和滚动遮挡。默认占位图标仍需替换，当前固定浅色，深色适配按产品需求决定。
5. **过期清理与试用**　最后一段休息实际结束满 24 小时后冷启动，分别核对自然到点和提前结束，旧留言不能短暂出现。按 [PRD 第 8 节](PRD.md) 安排学生试用和真实场景演示，补真机内存、耗电检查。虚构留言的真实模型调用不计入学生试用。语音输入与预约提醒仍属 P1。

## 两台电脑如何交接

1. **Windows 提交前**　检查 `git status` 和改动，提交源码、工程配置、共享运行配置和资源，排除个人配置、构建产物、密钥与真实留言。运行当前环境支持的检查，推送到 GitHub，记下分支和 `git rev-parse --short HEAD` 的结果。
2. **Mac 接收**　首次在终端执行 `git clone https://github.com/LZK-OMA/Recess.git`，使用有权访问仓库的 GitHub 账号认证，再进入 `Recess/`。已有仓库时先检查本地改动，在同一分支执行 `git pull --ff-only`。核对提交号，避免测到上一版。
3. **Mac 验证**　按[轻量测试策略](#后续轻量测试策略)选用例，日常用 iPhone 16 Pro 模拟器。涉及本机流程或离线能力时补样本 G。界面定稿后可单独用 iPhone 16 Pro Max 核对大屏。锁屏通知、耳机断开和外放行为另用真机复核。设备不可用时标为待测。
4. **回传结果**　记录提交号、Xcode 版本、系统和设备、用例、预期与实际结果。构建失败时附第一条完整错误及文件位置。Mac 上修复的代码也通过同一分支提交同步。

## 完成标准

Windows 上的文档或静态检查、Mac 编译、模拟器运行、真机验证和真实学生试用分别记录。未执行的项目标记为待测。首版交付前逐项核对 PRD 第 7 节，补齐其余 P0 功能和一次真实场景演示。

课程技术项可考虑以下组合，最终选择随技术方案记录。

| 候选项 | 答辩时可展示的证据 |
| --- | --- |
| b · AI | 现场改变 A、B 的原话，展示大模型对否定和下一步的不同处理 |
| d · 多线程与网络编程 | 展示网络请求与后台处理分工。等待时仍能操作，改口后旧结果失效，断网转本地方案 |
| e · 音频 | 播放和停止短引导，断开耳机后不外放，到点停止 |
