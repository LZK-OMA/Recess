# Recess · DeepSeek 模拟器联调

**第二轮已在 Mac 上用同济 Key 完成真实调用。** 以[交接记录](HANDOFF.md)中的 `2480040` 为基线。更早版本 `e6fe88b` 的官方接口 401 已解决。复测下面的业务校验时，请同时重启新代理、在 Xcode 重新编译 App。仅替换代理无法验证 Swift 端的修改。

## 第二轮结果与校验优化

第二轮有 17 次同济调用的页面观测，10 次显示「DeepSeek 整理 · 请核对」（58.8%），6 次显示「未能核实整理结果」，1 次超时。首次运行 A–F 为 4/6，另含改口、复测和补充输入。这个比率只衡量 App 最终采纳，不代表模型准确率。

**失败位置。** C 复测 1 次、E 两次、F 首次、G4 和 G5 各一次，都进入旧版 `checked == nil` 分支，已通过代理返回结构检查和 App 解码。代理只要求摘录在原话中连续出现，客户端还要核对完整分句、角色和权限。旧记录未保存拒绝字段或模型正文，不能把六次失败逐条归因。E 的反馈排序发生在校验之后，C 的几次离座选项也不完全相同。G1 单次超时的截图计时含检测开销，保留原有时限。

| 可复现的边界 | 本轮处理 | 仍须拒绝或回退 |
| --- | --- | --- |
| 原话未提分钟，模型照抄手选值 | 提示词分开手选条件与文本证据。只忽略与当前选择完全一致且无分钟表述的回填 | 凭空改时长、遗漏明确改口、把任务时长当成休息时长 |
| 摘录末尾保留了原句逗号或句号 | 先验证逐字子串，再清除两端分句符并核对整句。问号保留 | 否定、数字、位置或内部空格改变，进度与下一步错置 |
| 改口重复未变的状态或限制 | 忽略无变更的回填，仍核对本次更正。原话明确的状态可在本机补足以匹配反馈 | 仅凭设备、方案排序或模型猜测允许走动、播放。没有可行候选时回退 |
| 纯问题或明确暂不安排，模型两栏均为 null | 独立问题或明确推迟决定可显示无任务提示，保留原话可查看、编辑、删除 | 未识别内容、丢失实际任务、捏造答案、把「再说」填为任务 |

**无密钥对照。** 将同一份 [10 组边界测试](../app/RecessTests/ValidationRegressionTests.swift)放在 `2480040` 的临时快照和本轮实现上分别运行。旧版 2 组通过、8 组失败，新版 10 组通过。用例有意覆盖误拒和误采纳，输入与回复都是虚构的，没有重放真实模型输出。新版真实采纳率待测。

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

## Debug 排查

在 Xcode 的 Debug 控制台搜索 `[Recess.ai]`。一次已授权、仍有效的请求只输出一个固定类别。取消或过期的旧请求不会补记为成功。Release 不输出这些 App 调试码。代理终端的 `[relay.*]` 仅代表代理识别到的错误，诊断内容不加入请求和本机休息记录。

| 结果码 | 判读 |
| --- | --- |
| `acceptedCard`、`acceptedNoTask`、`preservedManual` | 采纳并显示卡片、采纳无任务、采纳建议且保留用户手改卡。后两种单列，不能计为模型生成了有效学习卡 |
| `rejected.emptyCard`、`rejected.missingCard` | 双空字段缺乏无任务依据，或缺失卡片 |
| `rejected.progressMismatch`、`rejected.actionMismatch` | 进度或下一步不完整、两者混淆或不来自原文。只记第一个发现的问题 |
| `rejected.durationMismatch`、`rejected.needMismatch`、`rejected.movementMismatch`、`rejected.soundMismatch` | 核对时长、状态、离座、声音与改口证据 |
| `rejected.invalidPlans`、`rejected.noFeasiblePlan` | 方案列表无效，或没有符合本次条件的候选 |
| `noChanges`、`unsupportedDuration`、`invalidInput` | 未核实到条件变化、时长不支持或内容过长。部分无效输入在本机拦截，不能据此推断上游调用次数 |
| `clientDeadline`、`transportTimeout`、`relayTimeout` | App 的 3 秒截止、URLSession 超时、代理返回 504。以首先到达的事件为准，三者不能重复计数 |
| `transportFailure`、`relayFailure`、`decodingFailure` | 本机连接、代理报错、App 解码失败。代理拒绝时另看 Mac 终端的固定原因码，如 `[relay.schema]`、`[relay.progress_excerpt]`、`[relay.upstream_timeout]` |

## Mac 验收清单

按[七组虚构样本](../samples/Recess-演示样本.json)固定场景、时长和原话。只输入样本文字与选项，禁止把预期答案送入模型。每次独立试验都从全新休息开始，离座、声音保持未指定，除 E 外关闭历史。E 每轮先在图书馆、脑子累、3 分钟下记录静休后「更累」和看远后「恢复了些」，正式发送时不手选状态。C 改口在同一次确认内进行，另行授权并单列。

建议预先安排两轮 A–F。每轮每项只计第一次尝试，失败后的重试另记。保留 A–F 首次采纳率，同时对 A、B、C、E、F 这五个有任务的样本统计「首次采纳且语义正确」比例，两轮目标至少 9/10。超时和回退留在分母。D、纯问题 G4 和暂缓 G5 单列核对无任务与原话可用性。记录提交号、系统版本、样本编号、首次或重试、固定结果码、人工核对结论即可。未看到回复、手改卡遮住模型结果等情况标记为未验证。未经再次确认不重发。

| 样本或操作 | 需要核实 |
| --- | --- |
| A、B | 方案都应原位静音。B 保留「还没看接口」的否定，不能把 A 的进度带过来 |
| C | 5 分钟走动后手改卡片，补充「只剩一分钟，也不能出去了。」。取消核对保留原方案。确认发送后变为 1 分钟且不离座，保留手改卡片。另测选本机、直接开始、改成 2 分钟需重选 |
| D、E | D 不凭空补任务。E 使用本机反馈改变排序，排除看远后切换。检查发送清单里没有反馈 |
| G1–G3 补充输入 | G1 核对「还没跑通第 17 组实验」与「稍后重试第 17 组」不漏项、不互换，超时记录具体来源。G2 区分论文第三章与补参考文献。G3 戴着耳机但不想听时保持静音 |
| G4、G5 补充输入 | 各选 3 分钟，分别输入「结果到底有几条？」和「先歇一下，回来再说。」。无答案、无假任务，结束页可查看原话。与断网 G 分开记录 |
| F | 核对仅有进度的卡片。另用真机离线入口测试有线、蓝牙耳机和音箱，蓝牙每次播放前核对设备名，拔出和切后台应停声且计时继续 |
| G 与拒绝联网 | 选「仅在本机使用」或停止代理后测试。另在真正断网的设备上跑完整 60 秒与延长，确认原话可见。停止代理只模拟服务不可用 |
| 异常与布局 | 等待中直接开始、修改条件或删除原话，旧结果不能覆盖操作。iPhone SE 第三代和 16 Pro 复测滚动时标题与状态栏间距、最大辅助字号和授权页操作 |

本轮已在 Windows 和 WSL 验证 Swift 核心 Debug 与 Release、代理单测及使用模拟上游的跨端 HTTP 往返。新代码仍需在 Mac 上运行 Xcode 测试和逐次授权的真实调用。真机音频、锁屏、真实断网和学生试用另行验收。
