# Codex Reset Guard

[简体中文](README.md) · [Contributing](CONTRIBUTING.md) · [Security and privacy](SECURITY.md) · [MIT](LICENSE)

Run long Codex tasks without constantly checking your quota. You decide how long to monitor and how many reset credits to use. The guard redeems a credit only when your remaining quota falls below the threshold you set.

**The included CLI runs on its own. No desktop app to install or open.** You can also monitor progress from the macOS menu bar or ask the Codex Skill to suggest a plan for your approval. This is an unofficial utility.

[Download standalone CLI](https://github.com/sssn-tech/codex-reset-guard/releases/download/v0.7.1/codex-reset-guard-0.7.1-cli-macos-arm64.zip) · [Download desktop app](https://github.com/sssn-tech/codex-reset-guard/releases/download/v0.7.1/codex-reset-guard-0.7.1-macos-arm64.zip) · [All releases](https://github.com/sssn-tech/codex-reset-guard/releases)

<p align="center">
  <img src="docs/images/walkthrough-en.gif" width="900" alt="Simulated session. Start monitoring at 12%. When quota drops to 4%, below the 5% threshold, the guard redeems one credit, verifies a refill to 100%, and stops.">
  <br>
  <sub>Simulation · The guard waits at 5% and redeems one credit at 4%. Quota returns to 100% and the session ends at its one-credit cap.</sub>
</p>

> [!IMPORTANT]
> **Redeeming a reset credit is irreversible.** Default rules trigger strictly below 5% remaining, check every 60 seconds, run for 8 hours, and spend at most 1 credit. Newly granted credits count toward that same cap. The guard never buys credits and never restarts or renews a session after exit.

## Quick start

Requires **macOS 14+**, system Python 3 and a compatible Codex CLI signed in with a ChatGPT account that supports resets. Prebuilt downloads target Apple Silicon. Building from source also requires Xcode Command Line Tools.

### Standalone CLI

Keep the included `codex-guard` client and `codex-guardd` background service in the same directory. Monitoring continues after you close the terminal that started it. **Before redeeming a credit, the guard still checks for a running, supported Codex process on your Mac.**

<p align="center">
  <img src="docs/images/cli-en.gif" width="900" alt="Standalone CLI demo. Check quota, confirm with YES, verify background polling and credit count, then stop. Selected JSON fields from a simulated account.">
  <br>
  <sub>Simulation · <code>headless: true</code> means the guard runs without a window. Commands return JSON for scripts and agents. Only selected fields are shown.</sub>
</p>

Enter the extracted directory, or run `make cli` from the repository root and open `build/cli`. Check your account, remaining quota, and available credits first.

**Starting requires at least one available reset.** Set `--max` between 1 and `maxSelectable`. If you have no credits, refresh after receiving one.

```sh
./codex-guard refresh
```

When you are ready to allow automatic redemptions, run the command below, review the printed terms, and type `YES` to confirm.

```sh
./codex-guard start --threshold 5 --max 1 --duration 8h --interval 60
```

- **Monitor and stop.** Check progress with `./codex-guard status` and stop anytime with `./codex-guard stop`. A redemption already sent cannot be recalled.
- **Thresholds and intervals.** Thresholds accept whole numbers from `2` to `100`, and polling intervals accept `1` to `300` seconds. Short intervals increase power use and may trigger rate limits. Only the interval can change mid-session.
- **Durations.** Pass whole minutes, hours, or days such as `45m`, `8h`, `2d`, or `forever`. Time asleep counts. A permanent session still ends at your credit cap or when the service exits.
- **History and locks.** Run `./codex-guard history --limit 20` to inspect local records for the last verified account. If a redemption outcome is uncertain, check your official account activity first, then run `./codex-guard unlock` interactively as the original user.
- **Single daemon.** Only one guard service runs per macOS user, and the standalone daemon has no system notifications. Before switching to the desktop app, end the session and run `./codex-guard shutdown` to stop the idle daemon.

### Optional desktop app

Download the desktop archive or build it from the repository root. The app is ad hoc signed and not notarized by Apple.

```sh
make app
open "build/Codex 额度守护.app"
```

Select **EN** at the top right. Opening the panel is read-only, so you can verify the signed-in account, quota, and credits before starting. Use the bell to opt into notifications and the pin to float the panel above other windows. Closing the window stops monitoring unless menu bar mode is enabled.

### Optional Codex Skill

To manage sessions from a Codex chat, install the local plugin from the repository root.

```sh
codex plugin marketplace add "$PWD"
codex plugin add codex-reset-guard@local-reset-tools
```

In a new chat, try “Use `$reset-guard` to suggest a conservative plan for tonight’s work.” The agent checks your quota and credits, recommends settings for the task and explains why. Approve the plan in one reply or change a single setting, such as the duration. Each session requires fresh approval and never renews on its own.

The [Skill](plugin/skills/reset-guard/SKILL.md) instructs the agent to ask for confirmation. Other processes under the same macOS user can pass authorization flags directly, so use this tool only in a trusted environment.

## Rules and limits

- **When a reset triggers.** The guard reads the lower of your main 5-hour and weekly quota windows and triggers strictly below the threshold, never when equal. Right before redeeming, it checks the account, signed-in user, live quota, and credit again.
- **Extra confirmation.** Immediate-spend risk, thresholds above 10%, and permanent sessions trigger a single combined confirmation in the desktop app, and are called out before the `YES` prompt in interactive CLI runs.
- **New credits.** The guard checks the inventory again before starting. [With zero credits](docs/images/zero-en.png) the panel shows zero and disables Start. New credits received during a session count toward its original cap. If you set a cap of two and use one, the guard can use only one more in that session, even if you receive three more.
- **Stops and safety locks.** Monitoring stops when time runs out, the credit cap is reached, the account changes or a refill cannot be verified. If the outcome is uncertain, the guard locks further redemptions. Verify the result with the original account before unlocking.
- **No guarantee against interruption.** Other devices share the same account quota, and local process detection cannot isolate a specific conversation. Sleep, dropped connections, rapid usage spikes, or rejected redemptions can still interrupt a task.

[Release notes](CHANGELOG.md) · [Build and test](CONTRIBUTING.md) · [Detailed guide in Chinese](docs/guide.zh-CN.md)
