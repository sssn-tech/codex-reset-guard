# 使用手册 · Codex Reset Guard

[返回项目首页](../README.md) · [English quick start](../README.en.md)

[查看绿色守护状态](images/active.png)。预览采用示例账号。右上角的地球按钮可切换中英文。账号栏显示本机 Codex CLI 登录的邮箱、套餐和账号 ID 末六位，有工作区名称时也会显示。将鼠标放在账号尾号上可查看用户 ID 尾号。点击眼睛图标可隐藏身份信息。语言和隐藏偏好保存在本机，重启后守护仍然关闭。

## 使用

在仓库根目录运行 `make app` 后双击 `build/Codex 额度守护.app`，或在源码目录运行 `/bin/bash plugin/launch.sh`。从源码启动需要 macOS 14 及以上、Xcode 命令行工具和支持重置卡的 Codex CLI。在 Apple Silicon、macOS 26.6、Codex CLI 0.177.4 上验证过读取。应用使用本地临时签名，未做 Apple 公证。

1. 确认当前 Codex CLI 账号、剩余百分比、自然刷新时间和卡片到期时间。打开窗口只读取数据。在深色面板点击「立即检查」、按 ⌘R 或从菜单栏选择「立即检查」可手动查询。
2. 选择 3%、5%（默认）或「自定义」，再选择本次授权张数。自定义填写 2–100 的整数，不带百分号。留空或输入无效值会禁用开始按钮。触发阈值只决定何时尝试兑换，实际能否使用由 Codex 决定。本次上限可选 1 至当前可用张数。零张时显示 0，禁用加减和启动按钮。**已经低于所选阈值时，确认开启可能立即用卡。**
3. 在面板或菜单栏点击「开始守护」。选择有限时长、阈值不超过 10% 且没有立即用卡风险时，直接开启，无需再确认。选择永久、阈值超过 10% 或有卡且剩余额度已严格低于阈值时，应用会显示[确认卡片](images/confirm.png)。多种提醒同时出现时只确认一次。按 Esc 或点击遮罩取消。若已有可用卡且首次复查时才发现低于阈值，程序先停止，等待重新确认。未操作的确认卡片在两分钟后自动取消。
4. 蓝色状态区代表守护未开启，绿色表示正在守护，显示阈值和本轮累计用卡数。首次立即检查，以后按设定的间隔轮询。手动检查本身不会用卡，不改变自动轮询时间。若自动检查在手动查询期间到期，会在手动查询结束后独立执行，仍按已授权规则判断是否用卡。点击「停止守护」终止本次授权，已发出的请求无法撤回。
5. 右上角图钉使面板浮在普通窗口上方。打开「关闭窗口后在菜单栏持续运行」，点击红色关闭按钮会隐藏窗口，菜单栏盾牌可查看状态、重新打开面板、开始或停止守护、置顶或退出。关闭开关后，关窗会退出应用。Cmd+Q 始终退出。后台和置顶偏好会保留，重启不会自动开始用卡，也不注册开机自启。

[Codex 官方套餐映射](https://github.com/openai/codex/blob/main/codex-rs/tui/src/subscription.rs#L17-L19)将 `prolite`、`pro`、`promax` 分别显示为 Pro 100、Pro 200、Pro 500。CLI 保留原始 `plan`，并提供 `planLabel` 显示名。守护状态切换使用 11° 斜切转场，时长 0.5 秒。

## 时长与新卡

- 默认 8 小时。自定义可填 1–999999 的整数，单位为分钟、小时或天。[永久守护](images/forever.png)没有到期时间，仍受张数上限约束。时长从成功开启算起，睡眠也计时。到期后不再发出新兑换，已发送的不能撤销。退出或重启不会自动续期。
- [当前无可用重置卡](images/zero.png)时不能开启。新卡到账后，点「立即检查」或运行 `codex-guard refresh`。可选张数取账号报告的余额与去重后有效卡明细数量中的较小值。过期卡或无法核实的卡不计入上限。
- 面板、菜单栏和 CLI 会在启动前核对卡数。若原先选择的张数已超出当前余额，本次不启动，请确认新的设置。
- 已开启的守护仍可使用同一登录用户后来收到的新卡。比如开始时有 2 张，上限设为 2 张。守护使用 1 张，另一张在别的设备上用完，此时可以等待新卡。即使后来补发 3 张，本轮也最多再用 1 张。已使用或被明确拒绝的卡不会在同一轮重复提交。
- 开启后，时长一栏显示剩余时间或「永久」。守护中不能改阈值、张数和时长，调整轮询间隔不会清零计数。点击右上角铃铛可申请 macOS 系统通知，默认关闭。开启后提示用卡成功、到期、中断或待核对。纯命令行版不申请系统通知。
- 两种宿主都在 `~/Library/Application Support/CodexResetGuard/events.jsonl` 记录开启、用卡、停止、到期或异常事件，包含时间、时长、阈值、上限和累计使用张数，不含账号、卡号和对话内容。

## 轮询间隔

- 守护中，面板从实际调度截止时刻计算倒计时。每秒只更新显示，不额外查询。轮询时显示「检查中」，读取失败时显示下一次重试的剩余秒数。面板显示最近一次检查的来源、结果和完成时间。手动检查完成后会立即更新，下轮自动检查后切回自动结果。轮询成功仅说明查询正常，实际兑换请查看重置历史。
- `codex-guard status` 中的 `nextPollInSeconds` 为剩余秒数，`lastPollAt` 和 `lastPollSucceeded` 为上次自动轮询的 Unix 时间戳（秒）与成功标记。自动结果单独保留。`lastCheckSource`、`lastCheckAt` 和 `lastCheckSucceeded` 表示面板最新显示的结果。尚无相应结果时省略这些字段。

- 选择 30 秒、60 秒（初始默认）或自定义 1–300 秒的整数。间隔保存在本机，可以在守护中调整。输入无效时不能新开守护，已有会话仍按上次有效值检查。调整间隔不会重置用卡计数。
- 每轮结束后再等待指定秒数。请求不重叠，电脑唤醒不会补发积压的查询。读取失败时延长等待，首次至少 15 秒，此后逐步翻倍，最长 300 秒。成功后恢复所选间隔。此机制只用于查询，不会自动重试结果未知的兑换。
- 低于 10 秒会显示应用内提醒，不会阻止设置。10 秒是本应用选定的提醒线。轮询使用 [Codex App Server 查询接口](https://learn.chatgpt.com/docs/app-server)，不会发起对话生成。每秒检查会增加耗电与请求量，建议日常使用 30 或 60 秒。
- 短间隔轮询会在一分钟内复用查询进程，使用[轻量读取选项](https://github.com/openai/codex/blob/main/codex-rs/app-server-protocol/src/protocol/v2/account.rs)省去额外的卡片明细查询。仅在账号及卡数匹配、剩余不低于阈值时复用卡片明细。兑换前始终通过新连接复查。

## 重置历史

在主页点击重置卡一行的「历史」，或从菜单栏选择「重置历史」。左上角箭头或 Esc 返回。查看历史不会暂停守护。[示例记录](images/history.png)使用模拟数据。

- 从 v0.5 开始，按本机最近核对的账号和用户分开记录自动用卡。只统计已确认兑换的张数。自然刷新、其他客户端用卡、升级前的活动均不补录。
- 每次显示本地时间、触发阈值、额度窗口、触发前和复查后的剩余百分比。多个窗口同时触发时显示其中较低的百分比。没有读到兑换后的数据就显示「未读取」。未确认的请求单独标示，不计入已用张数。
- 历史记录存放在 `~/Library/Application Support/CodexResetGuard/history/`，文件名使用账号和用户标识的摘要，不保存原始账号、邮箱或卡号。历史数据留在这台 Mac。若历史文件损坏，应用保留原文件并停止发送新兑换请求。
- [Codex 官方说明](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex)提供查看账号近 30 天重置卡活动的路径。到 Codex 桌面端「设置 → 用量与账单 → 用量限制重置 → 历史记录」查看。[App Server 文档](https://learn.chatgpt.com/docs/app-server)和本机 CLI 0.177.4 的协议没有提供这份历史的读取方法。

## CLI 与 Agent

本节示例假定已把命令所在目录加入 PATH。也可以在仓库根目录用 `./build/cli/codex-guard` 代替 `codex-guard`。

CLI 使用系统 `/usr/bin/python3` 和标准库。只用命令行时，把独立版的 `codex-guard` 和 `codex-guardd` 放在同一目录，加入 PATH，或在源码目录运行 `plugin/build-cli.sh` 后使用 `build/cli/codex-guard`。独立服务不依赖 SwiftUI 或 AppKit。安装包均需可用的 Codex 登录。

桌面版内置入口为 `Codex 额度守护.app/Contents/Resources/codex-guard`，源码版为 `plugin/codex-guard`。桌面版也可以无窗口运行，之后用 `show` 打开面板。当前用户只有一个守护实例。若独立版已占用运行锁（`uiAvailable=false`），请继续用 CLI 管理，结束后用 `shutdown` 退出空闲服务，再打开桌面版。打开桌面窗口后遵循窗口内的关窗开关。

```sh
codex-guard status
codex-guard refresh
codex-guard history --limit 20
codex-guard configure --threshold 5 --max 1 --duration 8h --interval 60
codex-guard configure --interval 30
codex-guard stop
codex-guard shutdown
```

- `status` 仅查看缓存，离线时返回 `online=false`。`refresh` 会在需要时启动后台服务，查询本身不会兑换。`history` 默认返回最新 20 条，范围 1–200。换账号后请先刷新。`usedCount` 只统计已确认的本机用卡。
- `configure` 只调整设置。桌面版还可使用 `--background on --pin on --language zh`、`show` 和 `hide`。隐藏需要开启菜单栏模式。
- 在交互式终端执行 `codex-guard start --threshold 5 --max 1 --duration 8h`，看清账号和条款后输入 YES 才会启动。每次 start 未填写时长均默认为 8h，可填 45m、12h、2d 或 forever。轮询参数为 `--interval`，也支持 `--interval-seconds`。
- 机器调用必须传 `--allow-reset`。阈值高于 10% 另需 `--allow-high`，可能立即用卡时另需 `--allow-immediate`。缺少时返回对应的确认错误，无需面板审批。提供 `--account-ref` 及首次刷新返回的临时标识可防止确认期间换号，账号变化或服务重启后失效。`--account-suffix` 可附加核对尾号。
- `configure --max` 和 `start` 会重新读取卡数。没有可用卡时返回 `no_resets`，超过当前上限时返回 `invalid_maximum`，无法验证库存时返回 `refresh_required`。命令失败时不会开启守护。
- JSON 中 `sessionExpiresAt` 是本轮到期时间，`expiresAt` 是卡片到期时间。时间戳均为 Unix 秒。`remainingSeconds` 是本轮剩余秒数，永久会话省略到期时间和剩余秒数。启动前请查看 `maxSelectable`（当前可选上限），而 `remainingBudget` 是已开启会话的剩余授权张数。`waitingForCards` 表示已开启的会话正在等新卡。`event` 和 `eventAt` 标出最近事件。遇到超时先查状态，避免重复启动。
- [配套 Skill](../plugin/skills/reset-guard/SKILL.md) 先根据当前余量、卡数、任务时长和用户明确指定的偏好，推荐一套完整参数并简述理由。人可以直接确认，也可以只说「改成 4 小时」。只改参数时会保留其余选择并展示修改后的整套方案。每次开始都需要在对话中明确同意，立即用卡、高阈值、永久守护的提醒合并到同一次确认。成功后回报到期时间、停止方式和已用张数，不自动续期。可说「用 $reset-guard 查看额度和守护状态」。
- 人类确认由 Agent 遵守 Skill 执行。本地套接字 `~/Library/Application Support/CodexResetGuard/control.sock` 限当前用户访问，但同一系统用户下的进程也可以传入上述参数。程序无法通过参数证明人类曾经确认。仅在信任的环境中使用。

## 规则与边界

- 只看 Codex 主额度的 300 分钟或 10080 分钟窗口，以剩余较低者为准。严格小于阈值才触发，等于阈值不触发。只显示实际返回的窗口。卡片到期本身不会触发。
- 检测到本机 Codex 桌面应用（含合并后的 ChatGPT 桌面应用）或受支持的 CLI 进程运行才会兑换。进程检测是近似判断，无法识别特定线程是否正在工作，某些 CLI 启动方式可能无法识别。**额度是账号级的**，同账号其他设备或共享用量同样可能导致触发。使用前确认 CLI 与工作中的 Codex 登录一致。
- 在最初同意的总张数内使用有明确标识的有效卡，包括新卡，按最早到期排序。兑换前重读额度与卡片，核对账号、登录用户和同一张卡。不购买任何额度，不直接访问登录凭据，不写入 Codex 配置。
- 额度读取失败时不发起兑换，运行中下轮再查。达到上限、账号改变或无法确认兑换后额度回升时停止。兑换结果未知时锁定，不自动重试。请先在 Codex 设置的用量历史中核实，再使用原账号从面板或交互式终端的 `codex-guard unlock` 解除锁定并刷新。解除锁定本身不会用卡。
- 电脑睡眠、断网、短时间大量消耗或服务拒绝兑换仍可能导致任务中断。程序不发送续跑消息，不能恢复已停止的线程。也请避免在多个设备或其他工具中同时授权同一张卡。
- 运行锁和未决请求的随机 UUID、账号用户摘要与时间位于 `~/Library/Application Support/CodexResetGuard/`。不保存卡号、账号或对话。启动脚本默认把构建产物缓存到 `~/Library/Caches/CodexResetGuard/`。

## 可选的 Codex 插件入口

CLI 和独立面板可直接使用。若希望从 Codex 对话中控制，在此目录执行以下命令注册本地市场并安装技能。保留源码目录供本地市场使用。

```sh
codex plugin marketplace add "$PWD"
codex plugin add codex-reset-guard@local-reset-tools
```

在新会话中调用 `$reset-guard` 或说「打开额度守护面板」。技能通过配套 CLI 与同一应用交互。卸载入口可运行 `codex plugin remove codex-reset-guard@local-reset-tools` 和 `codex plugin marketplace remove local-reset-tools`。
