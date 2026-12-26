# Recess · DeepSeek 模拟器联调

**最近一次真实验收为第三轮 `371f4ca`。** Mac 上通过同济网关调用 DeepSeek，有任务的首次有效结果为 **8/10**，目标为 **至少 9/10**。本轮修改的真实效果待测。复测时用同一提交重启代理并重新编译 App。

## 第三轮发现与本轮改动

第三轮两批 A–F 的首次采纳为 11/12，包含两次 D 无任务。排除 D 后，9/10 生成返回卡。其中一次 F 显示了正确的进度却推荐静休，因此只有 8/10 同时满足返回卡、限制和最终方案要求。全部 45 次真实调用另含改口、复测和扩展，采纳 34 次（28 张卡、6 次无任务），语义正确 33 次。9 次校验拒绝和 2 次代理等待上游超时均回退。

- **A/E 的 8 次进度拒绝**都来自相同留言。完整的「接口有 10 条」与「回来看看筛完剩几条」在旧版即可通过。代理要求非空摘录是原文子串，缺项、截短和错置仍可能通过代理。第三轮没有保留模型正文，无法还原每次具体原因。本轮用另一组虚构示例提醒模型同时摘取当前数量和后续核对动作。客户端区分计划中的数量与已知进度，缺少必要进度仍回退。
- **F 的一次错荐**能用三种虚构回复复现。模型漏填声音意愿、返回静音或把静休排第一时，App 根据本人当下明确想听的完整分句，在可行方案中优先推荐引导。仍须通过卡片和候选校验，静音限制优先。只有耳机、他人的意愿或不确定表达均不能开启引导。播放须另行手动操作。
- **C 的一次时长拒绝**不能仅凭终态码区分遗漏和回复旧时长。两者与遗漏离座限制分开测试，拒绝后保留已确认的时间和限制。另在旧版用虚构回复复现了改为 2 分钟时丢失新限制的问题。现在先保留限制，再请用户重选时长，期间不向代理发送。

## 继续保持的校验边界

| 可复现的边界 | 本轮处理 | 仍须拒绝或回退 |
| --- | --- | --- |
| 原话未提分钟，模型照抄手选值 | 提示词分开手选条件与文本证据。只忽略与当前选择完全一致且无分钟表述的回填 | 凭空改时长、遗漏明确改口、把任务时长当成休息时长 |
| 摘录末尾保留了原句逗号或句号 | 先验证逐字子串，再清除两端分句符并核对整句。问号保留 | 否定、数字、位置或内部空格改变，进度与下一步错置 |
| 改口重复未变的状态或限制 | 忽略无变更的回填，仍核对本次更正。原话明确的状态可在本机补足以匹配反馈 | 仅凭设备、方案排序或模型猜测允许走动、播放。没有可行候选时回退 |
| 纯问题或明确暂不安排，模型两栏均为 null | 独立问题或明确推迟决定可显示无任务提示，保留原话可查看、编辑、删除 | 未识别内容、丢失实际任务、捏造答案、把「再说」填为任务 |

回归用例分布在[摘录校验](../app/RecessTests/ValidationRegressionTests.swift)、[意图与限制](../app/RecessTests/SuggestionReviewTests.swift)和[授权及回退流程](../app/RecessTests/DeepSeekFlowTests.swift)。测试使用虚构回复，不能据此推算真实有效率。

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

出现 `[Recess.ai] rejected.progressMismatch` 时，查找紧邻其前的 `[Recess.review] progress.*`。每次仍只计一个终态。子码只描述最先发现的差异，不附原话、模型内容、用户标识或请求参数。

| 进度子码 | 客户端发现的差异 |
| --- | --- |
| `missing` | 有明确的进度分句，模型只返回下一步。两栏都空由 `emptyCard` 校验 |
| `outsideSource` | 无法从原话取得有效摘录。一般改写会先被代理以 `relay.progress_excerpt` 拦截 |
| `partialClause`、`multipleClauses` | 仅摘了分句的一部分，或合并了多个分句 |
| `wrongRole`、`conflictingFacts` | 把其他分句用作进度，或多条已知进度无法与单一字段对应 |

## Mac 验收清单

按[七组虚构样本](../samples/Recess-演示样本.json)固定场景、时长和原话。不要把预期答案送入模型。每次独立试验都从全新休息开始，正式组的状态、离座、声音均不手选，除 E 外关闭历史。每批 E 先清空历史，在图书馆、脑子累、3 分钟下记录静休后「更累」和看远后「恢复了些」，再新开休息。A/E 手选「脑子累」的对照、C 改口、重试和扩展组分别记录。改口在同一次确认内进行，另行授权。

预先安排两批 A–F。每批每项只计第一次尝试。保留 A–F 首次采纳率（分母 12），另对 A、B、C、E、F 统计首次有效率（分母 10）。必须采纳且人工核对进度、下一步、限制和最终展示方案均正确才计有效。超时和回退留在分母，未看到回复、手改卡遮住模型结果等情况标为未验证。记录提交号、系统版本、样本编号、分组、终态码与可用子码、实际方案和核对结论。代理与客户端超时分开统计，未经再次确认不重发。

| 样本或操作 | 需要核实 |
| --- | --- |
| A、B | 都应原位静音。A 保留当前 10 条和待核对动作，不预测剩余数量。B 保留「还没看接口」的否定，不能把 A 的进度带过来 |
| C | 5 分钟走动后手改卡片，补充「只剩一分钟，也不能出去了。」。取消核对保留原方案。确认发送后变为 1 分钟且不离座，保留手改卡片。另测选本机、直接开始、改成 2 分钟需重选 |
| C 及 F 的 2 分钟改口 | 分别试「只剩两分钟，也不能出去了」与「只剩两分钟，别出声」。取消保留原方案。选仅本机或确认发送均应回首页、不发出改口请求。重选 3 分钟再授权整理，不恢复走动或引导 |
| D、E | D 不凭空补任务。E 卡片同 A，依据本机历史优先看远，排除看远后切换。检查发送清单里没有反馈 |
| G1–G3 补充输入 | G1 核对「还没跑通第 17 组实验」与「稍后重试第 17 组」不漏项、不互换，超时记录具体来源。G2 区分论文第三章与补参考文献。G3 戴着耳机但不想听时保持静音 |
| G4、G5 补充输入 | 各选 3 分钟，分别输入「结果到底有几条？」和「先歇一下，回来再说。」。无答案、无假任务，结束页可查看原话。与断网 G 分开记录 |
| F | 确认页首选 5 分钟听引导，只有「刚写好报告标题」进度，无下一步，不自动播放。另测仅提耳机和手选静音。真机离线入口测试有线、蓝牙耳机和音箱，蓝牙每次播放前核对设备名，拔出和切后台应停声且计时继续 |
| G 与拒绝联网 | 选「仅在本机使用」或停止代理后测试。另在真正断网的设备上跑完整 60 秒与延长，确认原话可见。停止代理只模拟服务不可用 |
| 异常与布局 | 等待中直接开始、修改条件或删除原话，旧结果不能覆盖操作。iPhone SE 第三代和 16 Pro 复测滚动时标题与状态栏间距、最大辅助字号和授权页操作 |

**本轮无密钥验证**　首批新增的 10 项行为测试在 `371f4ca` 的临时副本上有 6 项失败，涉及进度与计划的区分、引导意愿和改口后重选时长。修复并补充反例后，Windows 上 Node.js 24.16.0 的 24 项测试全部通过，WSL 中 Swift 6.0.3 的 Debug 与 Release 各 104 项全部通过。Swift 与 Node 模拟 HTTP 往返也已通过。

新代码仍需在 Mac 上用 Xcode 和 iPhone 16 Pro 模拟器（iOS 18.0+）运行测试，逐次授权验证同济网关的真实效果。真机音频、锁屏、真实断网和学生试用另行验收。
