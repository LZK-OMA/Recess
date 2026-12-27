# Recess · 大学生智能休息助手

<img src="app/Recess/Window.xcassets/WindowPlan.imageset/WindowPlan.png" width="300" align="right" alt="窗边的小鸟在书本上休息">

**[R15 稳定版](https://github.com/LZK-OMA/Recess/tree/r15-stable)** · iOS 18+ · SwiftUI · 移动应用开发期末项目

自习时想歇几分钟，又怕回来忘了做到哪里？Recess 可以按当下的感受安排一次短休息，结束时把你留下的学习进度和下一步放回眼前。

默认休息 **5 分钟**。点「开始休息」就能安静地歇一会儿，也可以「只计时」。这两项都可以离线使用。

[运行与测试](docs/HANDOFF.md) · [AI 配置](docs/DEEPSEEK.md) · [验收记录](docs/TEST-v1.3.md)

<br clear="right">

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
| 界面与插画 | [四页设计稿](docs/Design/Recess-D-v1.3/README.md) · [App 插画来源](docs/Design/Recess-D-v1.3/Artwork.md) |
| 维护与复测 | [工程结构、测试命令和历史版本](docs/HANDOFF.md) |
