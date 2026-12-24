# Security and privacy · 隐私与安全

## Reporting a problem

Please use **Security → Report a vulnerability** on GitHub if private reporting is enabled. Otherwise open a minimal issue requesting a private contact channel. Do not include sensitive details in the public issue. Never reproduce a bug with real reset credits.

若仓库已开放私密报告，请从 GitHub 的 **Security → Report a vulnerability** 提交。若入口不可用，请只在 Issue 中请求私下联系。不要公开利用细节或真实账户资料，也不要为了复现消耗重置卡。

## Trust boundaries

- Codex Reset Guard is an independent project. It starts the local `codex app-server --stdio` process. That process handles sign-in and network calls. This project has no separate remote service or telemetry. Use a trusted Codex installation and PATH.
- The app shows the email, workspace and part of the account identifier. The eye button masks these in the panel. A screenshot taken before masking can reveal them.
- The CLI uses a per-user Unix socket with a peer user-ID check. Processes under the same macOS login can send commands, including authorization flags. The Skill's chat confirmation is a convention for cooperating agents. It cannot establish that a human supplied a flag.
- Quota is shared across account activity. A running Codex process provides no guarantee that a particular task caused the drop. A dispatched reset cannot be cancelled. A timeout or unknown result is never a reason to retry automatically.
- The desktop app is ad hoc signed. Distribution archives are built locally without Apple notarization. Build from trusted source when in doubt.

## Local data

The runtime directory is `~/Library/Application Support/CodexResetGuard/`.

| Item | Contents |
| --- | --- |
| `history/*.json` | Local attempts and outcomes, keyed by a digest of the account and login. Treat the digest as private. |
| `pending` | Unresolved request ID, timestamp and account scope. Keep this file until the original user verifies the result. |
| `events.jsonl` | Timing, limits, usage and lifecycle events. |
| `control.sock`, `guard.lock` | Local control and single-instance coordination. |

macOS stores display, interval and notification preferences separately. The source launcher may build into `~/Library/Caches/CodexResetGuard/`. Uninstalling the plugin leaves local history intact.

## 分享前请脱敏

- 请勿上传登录文件、令牌、卡号、请求 ID、账号尾号、工作区名称、完整 CLI 输出、个人历史文件或真实账号截图。请使用模拟数据描述现象。
- 同一 macOS 用户下运行的程序可以传入用卡参数。只在信任的机器和 Agent 环境中使用，建议从有限时长和较小的张数上限开始。
- 出现不明兑换时，先停止守护，再用原账号核对官方用量历史。确认结果后在面板或交互式终端解锁。不要手动删除 `pending` 或重复发出请求。
