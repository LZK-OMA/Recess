# Recess · DeepSeek 模拟器联调

旧版 `e6fe88b` 仅直连 DeepSeek 官方。用同济签发的 Key 请求官方接口时，Mac 端记录了 HTTP 401。新版默认改用同济平台，仍由 Mac 上的代理接收模拟器的请求。原有模拟器版本可直接测试新代理，重新编译后可看到更新的发送说明。

## 首次联调

先在旧代理的终端按 Control-C 停止服务。在 Mac 上进入仓库根目录，检查本地改动，再同步 `main`。第一次克隆可参照[交接说明](HANDOFF.md)。

```sh
git status --short --branch
git pull --ff-only
git rev-parse --short HEAD
node --version
open app/Recess.xcodeproj
bash server/start.sh --check
```

- 使用 [Node.js](https://nodejs.org/) 22 或更高版本，无需安装 npm 包。到[同济平台](https://agi.tongji.edu.cn/system/my-apikey)管理 Key。若旧 Key 已发给其他平台，建议撤销并重新生成。无需另外申请 DeepSeek 官方 Key。
- **先核对接收方。** 终端应显示 `agi.tongji.edu.cn`，然后提示输入 `TONGJI_API_KEY`。只粘贴新 Key 本身并回车，输入不回显。若提示输入的是 DeepSeek 官方 Key，请停止并检查是否拉到了新版。已设置同济环境变量时脚本直接使用它，可先运行 `unset TONGJI_API_KEY` 强制重新输入。不要把密钥发到聊天、写进仓库、Swift 源码或 Xcode Scheme。
- `--check` 先发送带认证的 `GET /v1/models`，核对返回列表中有 `DeepSeek-V4.1-Flash`。不发留言，不生成内容。校验通过后自动启动代理，仍需在 App 实测一次对话。普通启动 `bash server/start.sh` 会跳过模型列表检查。
- 看到 `127.0.0.1:8787` 的监听提示后保持窗口打开。仅在可信的个人电脑上按需运行，测试完按 Control-C 停止。代理拒绝浏览器跨站请求，其他本机进程仍可能访问该端口。没有对局域网开放，也没有提供公网部署所需的用户鉴权。
- Xcode 选 **Recess**、**iPhone 16 Pro** 和 **iOS 18.0+**，按 ⌘R。Debug 的「设置 → 开发预览 → 留言整理」保持「仅保留原话」。选 3 分钟，填入下方的虚构留言。

> 脑子有点累，想出去走走，可电脑没人看。接口有 10 条，回来看看筛完剩几条。

点「用 DeepSeek 整理」查看发送清单。核对后点「仅本次发送」。建议页显示「DeepSeek 整理 · 请核对」才表示本轮通过校验。检查方案为原位静音，已知进度是「接口有 10 条」，下一步是「看看筛完剩几条」。不应给出筛选结果。如果只看到「本地方案，保留原话」，请记录上方提示，先确认代理仍在运行。

首页的「帮我选个方式」和「只计时」始终可离线使用。真机隐藏联调入口。模拟器单独使用 [SimulatorInfo.plist](../app/SimulatorInfo.plist)，HTTP 例外只针对回环地址 `127.0.0.1`，可对照 [Apple 的 ATS 域名和 IP 例外说明](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsexceptiondomains) 检查构建后的 Info.plist。

## 接收平台与常见错误

| 用途 | Mac 启动命令 | 密钥变量 | 对话地址与模型 |
| --- | --- | --- | --- |
| 同济平台，默认 | `bash server/start.sh --check` | `TONGJI_API_KEY` | `https://agi.tongji.edu.cn/v1/chat/completions` · `DeepSeek-V4.1-Flash` |
| 直连官方，按需使用 | `bash server/start.sh deepseek --check` | `DEEPSEEK_API_KEY` | `https://api.deepseek.com/chat/completions` · `deepseek-flash` |

两个平台的 Key 不通用。代理不会切换平台重试，也不会跟随重定向。只有明确选择 `deepseek` 才使用[官方开放平台](https://platform.deepseek.com/api_keys)的密钥。真实调用会按对应平台的规则消耗额度。

| Mac 终端提示 | 排查方法 |
| --- | --- |
| HTTP 401 | 核对终端域名和签发平台是否一致，检查密钥状态。重置后清除对应旧环境变量，再重启代理 |
| HTTP 403 | 核对学校平台的访问网络要求、账号和模型权限 |
| HTTP 402 或 429 | 查看套餐额度或调用频率 |
| 模型列表缺少指定 ID | 核对当前套餐能用的模型名称，注意大小写。不要将学校 Key 拿去测试官方接口 |
| 等待超时或输出校验失败 | 记录提示类型。即使通过启动检查，对话响应仍可能过慢或不符合返回卡格式 |

反馈问题时只需提供平台名、状态码和固定错误提示。不要附上 Key、请求头、原始响应或私人留言。

## 发送与回退

- App 每次只发送核对过的本次原话、时长、场景和状态（如有）、离座与声音选项、当次改口（如有）。反馈排序留在本机。手改卡片、历史、验收答案和上一轮对话不会加入请求。
- [同济平台](https://nic.tongji.edu.cn/info/1195/1594.htm)兼容 OpenAI 接口。学校模式按[接入示例](https://blog.yeyupiaoling.cn/article/1794282369768)使用校方模型 ID，参照[同济模型客户端说明](https://marketplace.visualstudio.com/items?itemName=yurilzh.tongji-copilot)传入 `reasoning_effort: "none"`，通过提示词要求 JSON。官方模式沿用 [DeepSeek 对话 API](https://api-docs.deepseek.com/zh-cn/) 和 [JSON 输出说明](https://api-docs.deepseek.com/zh-cn/guides/json_mode/)。两者都使用非流式请求并严格校验返回结果。
- 代理不保存对话，不向 App 下发密钥，不记录请求或上游错误正文。已经发送的内容受服务方的数据政策约束，清除设备上的留言不会撤回请求。联调请用虚构信息。
- 代理只接受 `POST /v1/rest` 和至多 8 KiB 的 JSON，等待上游最多约 2.8 秒。App 从开始整理起最多等 3 秒。拒绝、超时、断网或结果无法校验时回到本机静休，原话仍在，不自动补发。等待中可直接开始或删除留言。手改卡片优先保留。
- 代理检查字段与原文引用。App 复核分句、时长、离座和声音许可等，再从允许的方案中选取建议。无法核实的解释不展示。规则覆盖的中文表达有限，遇到未识别的改口时请核对当前时长，必要时点「修改条件」。改口再次确认后，可明确识别的新时长和更严格的条件会在本机先行生效。

## 无密钥验证

从仓库根目录运行。下列命令都不访问真实模型。Swift 核心测试使用 Swift 6.0.3，界面测试需另在 Xcode 按 ⌘U 运行。

```sh
node --test server/provider.test.mjs server/relay.test.mjs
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

旧版已验证 Swift 核心 Debug 和 Release、代理单测与模拟上游的 HTTP 往返。新版在 Windows 端使用模拟响应验证两种平台的请求和错误处理。尚未用同济 Key 实测新代理，也未在 Xcode 构建本轮版本。实际模型响应质量、3 秒内成功率、真机音频和锁屏行为、学生试用仍待单独验证。
