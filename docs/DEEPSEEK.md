# Recess R15 · AI 配置与排查

<a id="current"></a>
## 启用 AI

普通构建直接连接同济大学人工智能服务平台。用 Xcode 打开 `app/Recess.xcodeproj`，选择共享方案 **Recess**，按 ⌘R 运行，无需启动代理。未配置密钥也能使用本机方案和计时。

将自己的[同济平台](https://agi.tongji.edu.cn/) API Key 单独写入 UTF-8 纯文本文件 `api.md`，只写一行，不加标题、引号、代码块或 `Bearer` 前缀。文件大小上限为 4 KB。

| 运行环境 | 首次配置 | 修改或删除 |
| --- | --- | --- |
| 模拟器 · 普通 Debug | 在 Mac 上将 `api.md` 放到仓库根目录，与 `README.md` 同级。打开「设置 → 同济 AI 平台 → 重新检查」 | 修改后保存，下次发送前会重新读取，无需编译。清空或删除后会提示错误，App 不再沿用旧密钥 |
| 真机或 Release | 在「设置 → AI 服务」点「导入 api.md」，选择文件。密钥保存在本机钥匙串 | 在同一处点「更换密钥」或「删除密钥」。修改原文件不影响已导入的密钥，删除钥匙串条目也不会删除原文件 |

「api.md 格式正确」仅表示文件可读且格式通过。检查和导入都不会调用模型。Git 默认忽略 `api.md`，拉取代码后需在本机单独准备。请勿将文件加入 Xcode Target、提交到 Git 或放入反馈包。移除本机配置不会撤销平台上的密钥。

## 生成一次建议

1. 首页选好时长，点「让 AI 帮我选」，输入情况，例如「坐久了，肩膀有点僵，不能离座。登录页面写好了，回来继续调试登录接口。」
2. 点「确认发送内容」，核对原始留言、时长、场景、状态、离座和声音。调整方案时还会包含本次调整。删除姓名、学号等个人信息后再决定是否发送。反馈、手填学习记录和标为仅在本机使用的选项不会随请求发送。
3. 点「仅发送这一次」授权一次请求。每次调整都要重新确认。点「取消」会保留输入，点「不发送，使用本机方案」可直接离线安排休息。删除本机留言无法撤回已经发送的内容。

[直连客户端](../app/Recess/Domain/TongjiAssistant.swift)使用 `https://agi.tongji.edu.cn/v1/chat/completions` 和 `DeepSeek-V4.1-Flash`，禁止重定向，不自动重试。App 会[核对](../app/Recess/Domain/Assistance.swift)回复格式、分段总时长、原文依据和用户限制。一次发送到完成复核最多等待 8 秒。

等待期间可直接使用[本机方案](../app/Recess/Domain/LocalFallback.swift)或只计时。停止等待或开始休息后，迟到的回复不会覆盖当前安排。请求失败或复核未通过时，App 会保留留言和已有学习记录，按明确的久坐、眼酸等需求提供不离座、静音的方案。需求不明确时安排安静休息。

## 判断是否成功

普通 Debug 下，先在「设置 → 开发预览 → 留言整理」确认选择了「关闭模拟」。出现「本机方案」或「本机规则模拟 · 未调用 AI」时，当前安排来自本机。仅凭分段时长无法判断是否采纳了 AI 回复。

在 Xcode 控制台搜索 `[Recess.ai]`，查看本次请求的[处理结果](../app/Recess/Domain/RestViewModel.swift)。

| 结果码 | 含义与处理 |
| --- | --- |
| `acceptedCard`、`acceptedNoTask`、`preservedManual` | 已采纳。分别表示有学习记录、没有可提取的学习任务、保留手填记录。没有学习任务也可正常生成休息建议 |
| `keyUnavailable`、`authenticationFailed` | 无法读取凭据，或平台未通过认证。按运行环境检查文件、解锁设备或更换密钥 |
| `accessDenied`、`quotaExceeded`、`rateLimited` | 分别检查模型权限、可用额度、请求频率 |
| `transportFailure`、`transportTimeout`、`clientDeadline`、`serviceFailure` | 连接失败、网络超时、达到 App 等待上限或服务异常。可先使用本机方案 |
| `decodingFailure`、`rejected.*` | 回复内容无法解析或未通过复核。排查时记录错误码和界面表现 |
| `invalidInput`、`unsupportedDuration`、`noChanges` | 检查输入长度、1～30 分钟整数限制或本次调整是否明确 |

`[Recess.timing]` 中的 `send` 表示点击发送，不能单独证明平台收到请求。`terminal` 记录处理结果产生的相对耗时，`localVisible` 记录最终回退显示时间，不衡量等待中首次可用的本机方案。

如需从已有控制台日志提取固定事件，在仓库根目录执行 `node server/summarize.mjs --app-events < session.log`。只分享核对过的事件行，避免附上原始控制台、密钥或请求头。普通直连无需代理日志或双端对账。

## 开发测试

「本机规则模拟」适合离线演示。`bash server/test-demo.sh` 使用隔离测试和本机回环服务，不验证真实模型权限。出现「本机模拟服务」标识时，请切回普通 Debug 并按 ⌘R 后再演示直连。[旧版代理实验记录](https://github.com/LZK-OMA/Recess/blob/e036777b288c6312fa72f51ae27b0854786a99db/docs/DEEPSEEK.md)仅供追溯。
