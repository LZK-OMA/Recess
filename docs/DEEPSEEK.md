# Recess · DeepSeek 模拟器联调

本轮从离线版 `b00938f` 继续开发。那一版在 Mac 的 Xcode 16.0、iPhone 16 Pro 模拟器、iOS 18.0 上通过了 49 项核心测试与 4 项界面测试。下列变更需要新一轮 Mac 验证。

## 首次联调

在 Mac 上进入仓库根目录，检查本地改动，再同步 `main`。第一次克隆可参照[交接说明](HANDOFF.md)。

```sh
git status --short --branch
git pull --ff-only
git rev-parse --short HEAD
node --version
open app/Recess.xcodeproj
bash server/start.sh
```

- 使用 [Node.js](https://nodejs.org/) 22 或更高版本，无需安装 npm 包。真实联调前在 [DeepSeek 开放平台](https://platform.deepseek.com/api_keys) 创建 API Key，确认账户可用。真实调用可能产生费用。
- 在终端提示出现后粘贴密钥并回车，输入不回显。已设置 `DEEPSEEK_API_KEY` 时脚本直接使用它。不要把密钥发到聊天、写进仓库、Swift 源码或 Xcode Scheme。
- 看到 `127.0.0.1:8787` 的监听提示后保持窗口打开。仅在可信的个人电脑上按需运行，测试完按 Control-C 停止。代理拒绝浏览器跨站请求，其他本机进程仍可能访问该端口。没有对局域网开放，也没有提供公网部署所需的用户鉴权。
- Xcode 选 **Recess**、**iPhone 16 Pro** 和 **iOS 18.0+**，按 ⌘R。Debug 的「设置 → 开发预览 → 留言整理」保持「仅保留原话」。选 3 分钟，填入下方的虚构留言。

> 脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。

点「用 DeepSeek 整理」查看发送清单。核对后点「仅本次发送」。建议页显示「DeepSeek 整理 · 请核对」才表示本轮通过校验。检查方案为原位静音，已知进度是「接口有 10 条」，下一步是「看看筛完剩几条」。不应给出筛选结果。如果只看到「本地方案，保留原话」，请记录上方提示，先确认代理仍在运行。

首页的「帮我选个方式」和「只计时」始终可离线使用。真机隐藏联调入口。模拟器单独使用 [SimulatorInfo.plist](../app/SimulatorInfo.plist)，HTTP 例外只针对回环地址 `127.0.0.1`，可对照 [Apple 的 ATS 域名和 IP 例外说明](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsexceptiondomains) 检查构建后的 Info.plist。

## 发送与回退

- App 每次只发送核对过的本次原话、时长、场景和状态（如有）、离座与声音选项、当次改口（如有）。反馈排序留在本机。手改卡片、历史、验收答案和上一轮对话不会加入请求。
- 代理按 [DeepSeek 对话 API](https://api-docs.deepseek.com/zh-cn/) 和 [JSON 输出说明](https://api-docs.deepseek.com/zh-cn/guides/json_mode/) 请求 `deepseek-flash`，关闭思考，使用非流式 JSON。代理不保存对话，不向 App 下发密钥，不记录请求或上游错误正文。已经发送的内容受服务方的数据政策约束，清除设备上的留言不会撤回请求。联调请用虚构信息。
- 代理只接受 `POST /v1/rest` 和至多 8 KiB 的 JSON，等待上游最多约 2.8 秒。App 从开始整理起最多等 3 秒。拒绝、超时、断网或结果无法校验时回到本机静休，原话仍在，不自动补发。等待中可直接开始或删除留言。手改卡片优先保留。
- 代理检查字段与原文引用。App 复核分句、时长、离座和声音许可等，再从允许的方案中选取建议。无法核实的解释不展示。规则覆盖的中文表达有限，遇到未识别的改口时请核对当前时长，必要时点「修改条件」。改口再次确认后，可明确识别的新时长和更严格的条件会在本机先行生效。

## 无密钥验证

从仓库根目录运行。下列命令都不访问真实模型。Swift 核心测试使用 Swift 6.0.3，界面测试需另在 Xcode 按 ⌘U 运行。

```sh
node --test server/relay.test.mjs
swift test --package-path app
swift test --package-path app -c release
```

验证 Swift 与 Node 的实际 HTTP 往返时，在一个终端启动 `node server/fixture.mjs`，看到 18787 的监听提示后，在另一个终端运行以下命令。该测试只使用虚构样本 A，编译标记和端口检查共同防止误用真实代理。完成后在第一个终端按 Control-C 停止。

```sh
workdir=$(mktemp -d)
swiftc -swift-version 5 -D RECESS_FIXTURE app/Recess/Domain/*.swift server/Smoke.swift -o "$workdir/recess-smoke"
"$workdir/recess-smoke"
```

## Mac 验收清单

按[七组虚构样本](../samples/Recess-演示样本.json)逐项记录。除 E 外关闭个性化。每次记录提交号、系统版本、是否真正收到有效模型结果、用时和差异。截图与日志请避开密钥和真实留言。

| 样本或操作 | 需要核实 |
| --- | --- |
| A、B | 方案都应原位静音。B 保留「还没看接口」的否定，不能把 A 的进度带过来 |
| C | 5 分钟走动后手改卡片，补充「只剩一分钟，也不能出去了。」。取消核对保留原方案。确认发送后变为 1 分钟且不离座，保留手改卡片。另测选本机、直接开始、改成 2 分钟需重选 |
| D、E | D 不凭空补任务。E 使用本机反馈改变排序，排除看远后切换。检查发送清单里没有反馈 |
| F | 核对仅有进度的卡片。另用真机离线入口测试有线、蓝牙耳机和音箱，蓝牙每次播放前核对设备名，拔出和切后台应停声且计时继续 |
| G 与拒绝联网 | 选「仅在本机使用」或停止代理后测试。另在真正断网的设备上跑完整 60 秒与延长，确认原话可见。停止代理只模拟服务不可用 |
| 异常与布局 | 等待中直接开始、修改条件或删除原话，旧结果不能覆盖操作。iPhone SE 第三代和 16 Pro 复测滚动时标题与状态栏间距、最大辅助字号和授权页操作 |

本轮 Windows / WSL 已覆盖 Swift 核心 Debug 和 Release、代理单测与模拟上游的 HTTP 往返。未调用真实 DeepSeek，尚未在 Xcode 构建本轮版本。实际模型响应质量、3 秒内成功率、真机音频和锁屏行为、学生试用仍待单独验证。
