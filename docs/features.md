# Recess R15 · 功能实现说明书

[项目首页](../README.md) · [产品需求](PRD-v1.3.md) · [AI 协作记录](ai-collaboration-log.md) · [验收记录](TEST-v1.3.md)

从一次 5 分钟的休息开始，沿着用户操作找到对应的 Swift 代码和测试。课程技术项可直接查看 [b · AI 建议](#ai)、[d · 并发与网络](#concurrency)、[e · 语音与音频](#audio)。

<a id="flow"></a>
## 从选时长到接着学习

下面的例子可以离线复现。使用全新模拟器的默认偏好，从首页开始。「根据以往反馈推荐」默认关闭。已有个人记录时请保留原设置，关闭该功能会清空历史。

| 操作 | 观察结果 | 实现入口 |
| --- | --- | --- |
| 保持 5 分钟，点选「坐久了」和「眼睛酸」 | 先活动肩膀和手腕 1 分钟，再远眺 2 分钟、安静休息 2 分钟 | [首页](../app/Recess/Features/HomeView.swift) · [RestDraft](../app/Recess/Domain/RestDraft.swift) |
| 点「给自己留句话」，写下「登录页面写好了，回来继续调试登录接口。」点「查看休息方案和学习记录」，手动保存两栏 | 下一步为「继续调试登录接口」，已有进度为「登录页面写好了」。便签不改变休息安排 | [确认页](../app/Recess/Features/SuggestionView.swift) · [学习记录](../app/Recess/Features/NoteCard.swift) |
| 开始休息，在第 20 秒跳过第一段 | 整轮还剩 280 秒，远眺仍占 120 秒，最后的安静休息变为 160 秒 | [休息页](../app/Recess/Features/RestingView.swift) · [RestRoutine](../app/Recess/Domain/RestRoutine.swift) |
| 提前结束，点「再休息 1 分钟」，再次结束 | 两栏仍在。点「继续学习」后回到新首页，本轮留言和记录清除 | [结束页](../app/Recess/Features/ResultView.swift) · [RestSession](../app/Recess/Domain/RestSession.swift) |

[RecessApp.swift](../app/Recess/App/RecessApp.swift) 中的 `RestFlow` 根据 [RestViewModel](../app/Recess/Domain/RestViewModel.swift) 的 `page` 切换首页、确认页、休息页和结束页。只想歇一会儿时，可以直接从首页点「开始休息」或「只计时」，跳过确认页。

## 首页如何安排这几分钟

- **输入时长**　`RestDraft.parseCustomMinutes` 逐个检查数字，只接受 1～30 的整数。输入 1.5 不会被拼成 15。点确定后由 `chooseMinutes` 更新选择，取消时保留原时长。
- **匹配感受**　`RestDraft` 用集合保存感受，先排除不允许的活动，再按可用时间组合。想散步还需要能离座、明确愿意走且至少有 3 分钟。选择「不方便远眺」后，示例变为舒展 1 分钟、安静休息 4 分钟。
- **核对总时长**　`routine(for:)` 生成以秒为单位的分段。开始时 `RestSession` 再次检查方案是否与当前选择一致，并调用 `RestRoutine.isValid(for:)` 检查顺序和总时长。改短时间后不能沿用超时的旧方案。

<a id="ai"></a>
## AI 如何理解留言并核对建议

同样是「登录页面写好了，回来继续调试登录接口」，用「给自己留句话」时只保留原话。要让 AI 整理，可在「让 AI 帮我选」中加上「坐久了，肩膀有点僵，不能离座」。以下是这条输入经过的处理步骤。

1. **确认发送范围。** [授权页](../app/Recess/Features/DeepSeekConsentView.swift)展示接收方和内容。`requestDeepSeek()` 先固定本次输入，点「仅发送这一次」后 `sendOnce` 校验并消耗这次授权。取消保留文字，后续调整还要单独确认。
2. **请求模型。** [TongjiKey](../app/Recess/Domain/TongjiKey.swift) 在普通 Debug 模拟器每次发送前读取项目文件，真机和 Release 使用已导入的本机钥匙串条目。[TongjiAssistant](../app/Recess/Domain/TongjiAssistant.swift) 通过 HTTPS 调用同济平台的 DeepSeek 模型。[请求编码](../app/Recess/Domain/DeepSeekAssistant.swift)只包含本次授权的字段，反馈历史和手填学习记录留在本机。
3. **校验结构和含义。** 客户端先检查响应状态、JSON 和分段，再由 [CheckedSuggestion](../app/Recess/Domain/Assistance.swift) 结合[本机识别的原文依据](../app/Recess/Domain/PreviewAssistant.swift)核对候选、离座、声音和两栏摘录。例中走动与「不能离座」冲突，「调试登录接口」也不能写进已完成的进度。
4. **展示或回退。** 核验通过后才展示模型结果。只有感受时可以不生成学习任务。首次生成失败时，[本机方案](../app/Recess/Domain/LocalFallback.swift)可按明确的久坐或眼酸安排原位静音休息，原文仍可查看。调整休息方式时保留之前已确认或手填的两栏。

普通 Debug 下可在控制台查看 `[Recess.ai]` 记录。例如 `acceptedNoTask` 表示建议已采纳但没有学习任务。详细配置、字段和错误码见 [AI 配置与排查](DEEPSEEK.md)。

<a id="concurrency"></a>
## 等待网络时为什么仍能开始休息

[RestViewModel.analyze](../app/Recess/Domain/RestViewModel.swift) 在发送时生成请求编号，同时准备本机方案。网络工作与截止时间分别由两个任务处理。

| 环节 | 处理方式 |
| --- | --- |
| 网络与校验 | `Task.detached` 异步执行请求和回复核验。直连使用临时 `URLSession`，关闭缓存、Cookie 和重定向，不自动重试 |
| 控制等待 | 用 `ContinuousClock` 从点击发送开始计时。独立任务到达 8 秒上限就结束等待，无需等网络任务自行退出 |
| 防止旧结果覆盖新选择 | `resolve` 核对请求编号、页面及截止时间。开始计时、停止等待或修改留言会让原请求失效，即使回复随后到达也不能改写本轮安排 |

演示时可在等待中直接开始本机方案。观察计时页是否保持原计划，回退场景的受控复测见[测试脚本](HANDOFF.md#tests)。

<a id="timer"></a>
## 切到后台、跳过分段与到点提醒

**按截止时间恢复。** `start(timerOnly:)` 先写入本轮快照，成功后才切到休息页。快照包含截止时间 `endAt`。重新启动或回到前台时，`refresh()` 比较当前时间与截止时间，恢复计时或显示结束页。[RestSession](../app/Recess/Domain/RestSession.swift) 记录每段跳过的秒数，`RestRoutine.phase` 把省下的时间加到最后的安静休息，截止时间保持不变。若原方案只有活动段，第一次跳过时会补一个安静休息段。

**按整轮安排提醒。** 用户主动开启后，[BreakReminders.update](../app/Recess/Services/BreakReminders.swift) 为本轮截止时间安排一次静音通知，只显示「休息时间到了」。提前结束时撤销，延长后重新安排。它先等待旧调度任务完成清理，再提交新请求。拒绝通知权限不会影响计时。系统送达情况需按[提醒专项](HANDOFF.md#b01)查看通知中心。

<a id="record"></a>
## 学习记录与本机反馈

- **学习记录**　[NoteCard](../app/Recess/Features/NoteCard.swift) 共用一个两栏编辑器。下一步和已有进度可以分别留空。修改或删除原始留言会清除关联记录，单独修改休息安排会保留记录。保存失败时可以在编辑器内重试。
- **存档与清除**　[RestStore](../app/Recess/Domain/RestArchive.swift) 将当前会话和可选反馈一起写入应用支持目录的 `Recess/break.json`，采用原子写入。延长阶段静音休息 60 秒。选择任一退出操作时清除本轮会话，未退出时记录在休息结束满 24 小时后失效。
- **反馈推荐**　[FeedbackHistory](../app/Recess/Domain/FeedbackHistory.swift) 默认关闭。开启后按场景、感受集合和原计划时长匹配，每种情境分别保留最近三条单项和三条组合反馈。组合需完整执行并获好评才可复用。新的限制始终生效，关闭功能会清空历史。

<a id="audio"></a>
## 语音输入、语音引导与环境音

| 入口 | 怎样实现 | 设备与操作边界 |
| --- | --- | --- |
| 编辑留言时点「语音输入」 | [VoiceInputSession](../app/Recess/Features/VoiceInputSession.swift) 使用麦克风和 Speech 框架，要求设备本地识别普通话 | 单次最多 1 分钟。先查看或编辑转写结果，再决定是否加入留言。加入后仍需单独确认才能发送 |
| 3 或 5 分钟的语音引导 | [GuideControls](../app/Recess/Features/GuideControls.swift) 用 `AVSpeechSynthesizer` 播报 [GuideScript](../app/Recess/Domain/GuideScript.swift) 中与当前时间对应的提示 | 戴好耳机后主动播放。切后台或输出中断时暂停，计时继续，延长时不重播 |
| 休息中的雨声、林间鸟鸣或海浪声 | `AVAudioPlayer` 循环播放[本地音频](../app/Recess/Ambience/) | [AudioRoutePolicy](../app/Recess/Domain/AudioRoutePolicy.swift) 核对单一可用输出。蓝牙每次播放前确认设备。明确静音、只计时、语音引导或延长时不提供环境音 |

<a id="tests"></a>
## 去哪里核对测试

下表列出可复查的测试代码和人工检查入口。R15 已完成的验证范围以[验收记录](TEST-v1.3.md)为准。快速验收的两栏由测试者手填，真实 AI 另有试用反馈。模拟请求、实际模型、通知送达和耳机播放分别验证。

| 关注点 | 用例或检查入口 |
| --- | --- |
| 分钟输入与分段 | [RestDraftTests](../app/RecessTests/RestDraftTests.swift) 中的 `testCustomMinuteInputAcceptsOnlyWholeMinutesInRange`，以及 [RoutineTests](../app/RecessTests/RoutineTests.swift) 对每种时长的检查 |
| 发送范围、密钥变更、无效回复 | [TongjiAssistantTests](../app/RecessTests/TongjiAssistantTests.swift) 使用虚构凭据和模拟传输。[LocalFallbackTests](../app/RecessTests/LocalFallbackTests.swift) 检查本机安排和活动限制 |
| 迟到回复与重复授权 | [DeepSeekFlowTests](../app/RecessTests/DeepSeekFlowTests.swift) 中的 `testLateReplyCannotUndoLocalActionsOrTimeout` 和 `testEachCorrectionNeedsFreshConsentAndKeepsManualEdits` |
| 跳过、重开与两栏记录 | [RecessUITests](../app/RecessUITests/RecessUITests.swift) 中的 `testCombinedRestSkipAndRelaunchKeepTheSameDeadline` 和 `testConsentCancellationAndTwoFieldManualCard` |
| 存档写入失败与反馈 | [RestViewModelTests](../app/RecessTests/RestViewModelTests.swift) 中的 `testFailedResultEditsPreserveTheOriginalAndAllowRetry`，以及 [FeedbackHistoryTests](../app/RecessTests/FeedbackHistoryTests.swift) 对情境匹配的检查 |
| 到点提醒 | [提醒专项](HANDOFF.md#b01)分别检查自然到点和提前结束。对照调度日志、通知中心截图和实际截止时间，核实是否送达或撤销 |
| 转写与耳机 | [VoiceInputTests](../app/RecessTests/VoiceInputTests.swift)、[AudioRoutePolicyTests](../app/RecessTests/AudioRoutePolicyTests.swift) 和 [GuideScriptTests](../app/RecessTests/GuideScriptTests.swift) 检查状态与规则。实际声音和识别能力需用支持的设备核实 |
