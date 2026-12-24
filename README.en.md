# Codex Reset Guard

[简体中文](README.md) · [Contributing](CONTRIBUTING.md) · [Security and privacy](SECURITY.md) · [MIT](LICENSE)

An unofficial macOS utility that monitors Codex quota and redeems available reset credits under a per-session limit. Use the menu bar app, a standalone CLI, or a Codex Skill that suggests a plan and waits for your approval.

<p align="center">
  <img src="docs/images/en.png" width="320" alt="Idle desktop panel with a simulated account">
  &nbsp;
  <img src="docs/images/active-en.png" width="320" alt="Active session with poll countdown, remaining time and reset count">
</p>

> [!IMPORTANT]
> **Redeeming a credit is irreversible.** A new installation defaults to a threshold of 5%, a 60-second interval, an 8-hour session and a maximum of one credit. Newly granted credits share that same limit. The guard never buys credits or renews a session automatically.

## Quick start

Use macOS 14+, Xcode Command Line Tools, system Python 3 and a Codex CLI signed in with a ChatGPT account that supports resets. Tested on Apple Silicon. Run the commands from the repository root.

### Desktop

```sh
make app
open "build/Codex 额度守护.app"
```

Select **EN** at the top right. Opening the app reads the current account without starting a session. Check the account, remaining quota and available credits before starting. The bell opts into notifications. The pin keeps the panel above other windows. Closing the window stops monitoring unless menu bar mode is enabled.

### Standalone CLI

```sh
make cli
./build/cli/codex-guard refresh
./build/cli/codex-guard status
```

Both commands are read-only with respect to credits. Scheduled checks in an existing session still run. To enable monitoring, review the terms and type `YES` at the interactive prompt.

```sh
./build/cli/codex-guard start --threshold 5 --max 1 --duration 8h --interval 60
```

- Stop with `./build/cli/codex-guard stop`. A dispatched redemption cannot be recalled.
- Use a threshold of 2–100 and a polling interval of 1–300 seconds. Short intervals may increase power use and trigger rate limits. Only the interval can be changed mid-session.
- Duration accepts whole minutes, hours or days, for example `45m`, `8h`, `2d`, or `forever`. Time asleep counts. A permanent session still ends at the credit cap or when the service exits.
- `history --limit 20` shows local records for the last verified account. If the outcome is unknown, review account activity manually before using `unlock` as the original user.
- Only one service runs per macOS user. The standalone daemon has no UI or notifications. To switch to the app, use `shutdown` after your session ends.

### Codex Skill

```sh
codex plugin marketplace add "$PWD"
codex plugin add codex-reset-guard@local-reset-tools
```

In a new conversation, try “Use $reset-guard to suggest a conservative plan for tonight’s work.” The [Skill](plugin/skills/reset-guard/SKILL.md) asks for one explicit approval per session. You can change just one detail, such as the duration. Same-user processes can pass the authorization flags directly. Use the service only in a trusted environment.

## When a reset can happen

The guard checks the lowest remaining main five-hour or weekly allowance. A value equal to the threshold does not trigger a reset. The app asks for confirmation for immediate spending, thresholds above 10%, or permanent monitoring. It checks the account, user, quota and credit again before redemption.

You can start with zero credits. For example, if you start with one credit and a cap of two, use that credit, then receive three more, at most one additional credit can be used. The guard stops on expiry, a reached limit, a changed login or an unverified refill. Uncertain outcomes lock further redemptions.

Other devices may contribute to account usage. Process detection cannot identify a specific conversation. Fast usage, sleep, network errors or rejected requests can still interrupt work.

[Release notes](CHANGELOG.md) · [Build and test](CONTRIBUTING.md) · [Detailed guide in Chinese](docs/guide.zh-CN.md)
