# Recess · 大学生智能休息助手

**[R15 稳定版](https://github.com/LZK-OMA/Recess/tree/r15-stable)** · iOS 18+ · SwiftUI · 移动应用开发期末项目

自习时想歇几分钟，又怕回来忘了做到哪里？Recess 可以按当下的感受安排一次短休息，结束时把你留下的学习进度和下一步放回眼前。

默认休息 **5 分钟**。点「开始休息」就能安静地歇一会儿，也可以「只计时」。这两项都可以离线使用。

**期末材料**　[项目报告（PDF）](docs/Final/Recess-Report.pdf) · [项目报告（Word）](docs/Final/Recess-Report.docx) · [答辩演示（PPTX，含讲稿）](docs/Final/Recess-Defense.pptx)

[功能实现](docs/features.md) · [课程技术对照](#course) · [AI 协作记录](docs/ai-collaboration-log.md) · [运行与测试](docs/HANDOFF.md) · [AI 配置](docs/DEEPSEEK.md) · [验收记录](docs/TEST-v1.3.md)

## R15 界面预览

这组截图来自 iPhone 16 Pro 模拟器，展示一次 5 分钟的休息。学习记录使用手动填写的虚构示例。点击图片可查看原图。

| 选择时长 | 确认方案 | 安静休息 | 继续学习 |
| :---: | :---: | :---: | :---: |
| [![首页默认选中 5 分钟，可选感受或只计时](docs/Screenshots/R15/01-home.png)](docs/Screenshots/R15/01-home.png) | [![活动肩膀和手腕 1 分钟、远眺 2 分钟、安静休息 2 分钟](docs/Screenshots/R15/02-plan.png)](docs/Screenshots/R15/02-plan.png) | [![进入第 3 段安静休息，还剩 4 分 12 秒](docs/Screenshots/R15/03-resting.png)](docs/Screenshots/R15/03-resting.png) | [![休息结束，下一步是继续调试登录接口，已有进度是登录页面写好了](docs/Screenshots/R15/04-return.png)](docs/Screenshots/R15/04-return.png) |

这次跳过了前两段，没用完的时间都留给了最后的安静休息，所以第三张图里还剩 **4 分 12 秒**。提前结束后，学习记录会提醒你接下来做什么。

<a id="course"></a>
## 课程技术要求对照

[课程要求](docs/Research/要求.md)列出七项技术，至少选用三项。Recess 选用 **b、d、e**。下面用一次图书馆自习的场景说明三项技术各自解决的问题。

| 课程条目 | 学生能做什么 | 关键实现 | 验证入口 |
| --- | --- | --- | --- |
| **b · 人工智能** | 说出「坐久了，不能离座」和学习进度，得到原位休息建议，回来时看到下一步 | [同济 DeepSeek 直连](app/Recess/Domain/TongjiAssistant.swift)生成结构化建议，[本机核验](app/Recess/Domain/Assistance.swift)检查时长、活动限制和原话依据 | [建议如何被采纳](docs/features.md#ai) · [模拟回复测试](app/RecessTests/TongjiAssistantTests.swift) |
| **d · 多线程与网络** | 等待 AI 时就能开始本机方案，迟到的回复不会改掉已开始的休息 | [URLSession](app/Recess/Domain/DeepSeekAssistant.swift) 发送 HTTPS 请求，[Swift 并发任务](app/Recess/Domain/RestViewModel.swift)分别处理请求与超时，用请求编号识别过期结果 | [等待与取消](docs/features.md#concurrency) · [流程测试](app/RecessTests/DeepSeekFlowTests.swift) |
| **e · 音频** | 戴上耳机，主动播放语音引导或环境音。断开耳机时计时继续 | [AVFoundation 播放控制](app/Recess/Features/GuideControls.swift)分别使用语音合成和本地音频播放器，[输出设备检查](app/Recess/Domain/AudioRoutePolicy.swift)决定何时允许播放 | [声音与设备限制](docs/features.md#audio) · [音频路由测试](app/RecessTests/AudioRoutePolicyTests.swift) |

上表链接到实现和测试用例。已完成的模拟器验收、真实 AI 试用和仍需设备验证的项目见 [R15 验收记录](docs/TEST-v1.3.md)。

> [!NOTE]
> **无需 API Key 即可运行 Recess。** 计时、本机休息方案和手动记录学习进度都可以离线使用。
>
> 「让 AI 帮我选」使用同济大学人工智能服务平台的 DeepSeek 模型。仓库不包含密钥，使用此功能需自备同济平台的 API Key。详见[配置 AI（可选）](#ai-setup)。

## 在 Mac 上运行

1. 用 **Xcode 16 或更高版本**打开 [app/Recess.xcodeproj](app/Recess.xcodeproj/)，选共享方案 **Recess** 和 **iPhone 16 Pro** 模拟器，使用 iOS 18 或更高版本。
2. 按 **⌘R** 启动普通 Debug。日常使用无需启动 Terminal、Node.js 或本机代理。
3. 首页可选 5、10、15 分钟，也可点「自定义」输入 1～30 的整数。想快速试完一轮，输入 1，点「只计时」，等到点后点「继续学习」。

需要复现这次交付时，按[稳定版下载说明](docs/HANDOFF.md#current)获取 `r15-stable` 对应的工程。

## 试一次带学习记录的休息

> 坐久了，肩膀有点僵，不能离座。登录页面写好了，回来继续调试登录接口。

| 想做什么 | 怎么操作 |
| --- | --- |
| 在座位上休息 | 选 5 分钟，点「坐久了」和「眼睛酸」。确认安排后开始，某一段不方便做时可以跳过 |
| 留下学习进度 | 点「给自己留句话」写下便签，再点「查看休息方案和学习记录」即可手动记录进度。便签只保存在本机，不影响推荐 |
| 让 AI 整理上面的留言 | 配置密钥后点「让 AI 帮我选」，输入示例，点「确认发送内容」核对，再点「仅发送这一次」 |
| 回来接着学 | 查看「下一步」和「已有进度」。点「再休息 1 分钟」会保留记录，点「继续学习」或「今天就到这里」会清除本次留言和学习记录 |

示例中，已有进度是「登录页面写好了」，下一步是「继续调试登录接口」。没有学习任务时可以只生成休息建议。AI 等待期间就能用本机方案，最多等待 8 秒，失败后不会自动重发。

<a id="ai-setup"></a>
## 配置 AI（可选）

- **模拟器普通 Debug**　把只含一行同济 API Key 的 UTF-8 文件 `api.md` 放在 Mac 的仓库根目录，与 `README.md` 同级。修改后下次发送生效。清空或删除后会提示错误，仍可离线休息。
- **真机或 Release**　在「设置 → AI 服务」导入文件，密钥保存到本机钥匙串。更换或删除请在 App 内操作。
- **隐私**　Git 会忽略 `api.md`，拉取仓库时不会带上密钥。请勿将它加入 Xcode Target 或分享给他人。每次联网前都要确认，反馈和手填学习记录留在本机。[查看发送内容、错误码与排查方法](docs/DEEPSEEK.md)

## 项目资料

| 内容 | 文档 |
| --- | --- |
| 为什么做、服务谁 | [调研与证据边界](docs/Research/README.md) · [课程要求](docs/Research/要求.md) |
| 功能范围与验收条件 | [产品需求 v1.3](docs/PRD-v1.3.md) · [R15 快速验收与结果](docs/TEST-v1.3.md#quick) |
| 功能如何实现、如何复测 | [功能实现说明书](docs/features.md) · [功能与测试对照](docs/features.md#tests) |
| 开发过程与人工决策 | [AI 协作开发记录](docs/ai-collaboration-log.md) |
| 界面与插画 | [四页设计稿](docs/Design/Recess-D-v1.3/README.md) · [App 插画来源](docs/Design/Recess-D-v1.3/Artwork.md) |
| 维护与复测 | [工程结构、测试命令和历史版本](docs/HANDOFF.md) |
