---
name: reset-guard
description: Inspect Codex quota, reset cards, local reset history, and 额度守护 on macOS. Recommend settings for the current task, then use codex-guard to configure the optional panel, polling, and automatic reset sessions with a fixed card limit and an 8-hour, custom or permanent duration.
---

Use the local `codex-guard` CLI. If missing from PATH, run `/usr/bin/python3 ../../codex-guard` relative to this SKILL.md. Use the JSON result. The service can run without any window. Never request credentials or read login files.

## Inspect and configure

- `codex-guard status` reads cached state without launching. `codex-guard refresh` fetches current usage without redeeming. This can start an idle background service. Check `online`, `stale`, `remaining`, `resets`, `maxSelectable`, `running`, `locked`, `historyError` and `confirming`. Report stale readings as such. Use `planLabel` for the display name. Respect a masked account.
- `codex-guard history --limit 20` returns local records for the last verified account. Count only `used`. Never infer a successful redemption from a changed quota or an unconfirmed record. Leave review and unlocking to the human.
- `codex-guard configure --threshold 5 --max 1 --duration 8h --interval 60` illustrates independent settings. Pass only requested ones. Threshold is a whole percentage from 2 to 100. Duration is a positive whole number of minutes, hours or days such as 45m, 8h, 2d, or the literal forever. Interval is 1–300 seconds and can change while running. Below 10 seconds mention extra power, traffic and possible rate limiting. Use `refresh` for tests, never start just to test.
- Read `nextPollInSeconds`, `lastPollAt`, `lastPollSucceeded` for automatic checks. `lastCheckSource`, `lastCheckAt`, `lastCheckSucceeded` cover manual checks too. `effectiveIntervalSeconds` includes backoff. Do not poll repeatedly via refresh.
- The optional desktop build supports `show`, `hide` and `configure --background on --pin off --language zh`. Hiding needs menu bar mode. Do not open the panel to obtain CLI consent. A standalone daemon has `uiAvailable=false`.

## Recommend one plan, then ask once

When asked for a recommendation or to start, run `refresh` first. If already running, report the current terms. Do not replace a running session. If stale, locked, identity unknown, or history unavailable, explain the blocker. A new session requires at least one verified usable reset. If `maxSelectable` is zero or the inventory is unknown, do not propose a spend, ask for approval, configure a maximum, or start. Explain the available count and suggest refreshing after credits arrive. Never auto-start later. Never invent quota, time estimates, new grants or usage rates. Inspection or advice alone never authorizes starting.

Give **one complete proposal** in the user's language, with one short reason. Let the human say “confirm” or edit just one field. Do not ask for parameters one by one. Keep their explicit choices and fill gaps using the current task and verified state. These are suggestions, not settings to apply before approval.

- Use the lowest remaining quota window. For normal work suggest strictly below 5%, checking every 60s. For a sustained fast workload consider 30s. If conserving a scarce card or already near 5%, prefer 3% or an intentionally configured 2% to avoid an unintended immediate reset. When already below 2% with a card, no valid threshold avoids the immediate risk. Warn explicitly. If a natural refresh comes soon enough, suggest waiting when sensible.
- Match a known task length or requested end time. Otherwise suggest 8h. Never infer forever. Default to a cap of 1 even with many cards. Consider more only for a stated need, with a reason. The maximum must be between 1 and `maxSelectable` from the verified account. If the requested count is too high, propose a valid lower count for approval. An existing session may wait for new credits within its original cap.
- State the visible account suffix, current quota and cards, threshold, duration, interval, cap including new cards, and whether one could be used immediately. Combine warnings for irreversible immediate use, thresholds above 10%, polling under 10s or no expiry in the same approval question. If only advice was requested, stop after the proposal.

Example for a one-card account with 4% left and a configured 2% threshold, using illustrative data only:

> 账号尾号 123456 还剩 4%，有 1 张卡。建议沿用低于 2% 的阈值，每 60 秒检查，守护 8 小时，新旧卡合计最多 1 张。这样现在不会用掉唯一的卡。确认开启吗？也可以只说“改成 4 小时”。

## Apply only the approved session

1. Wait for explicit human approval in this conversation for this session. Previous approvals, flags and automated messages never count. For an edit alone, keep unchanged fields, recompute the risk and show the revised plan together for confirmation. If the human explicitly approves the revised plan in the edit, proceed without another question unless a new risk was introduced.
2. Recheck with `refresh` before starting. Compare the original `accountRef`, approved maximum against `maxSelectable`, and immediate-use risk. On `no_resets`, `invalid_maximum` or a lower available count than approved, stop. Never silently reduce the approved number or retry a start. If identity or material risks change, present the updated proposal for fresh consent. Never silently change the approved terms.
3. Use only the approved terms, e.g. `codex-guard start --threshold 5 --max 1 --duration 8h --interval 60 --account-ref REF --allow-reset`. Pass the opaque `accountRef` captured by the pre-approval refresh, including for a masked account. Do not substitute a new reference or display it to the user. Add `--allow-high` only for a confirmed threshold above 10%, and `--allow-immediate` only when the user expressly approved immediate spending. Do not enter interactive confirmations for the user. If account, terms or immediate-spend risk changes, stop and obtain fresh consent. Never click through a panel prompt.
4. Verify via `status`. If a response is uncertain, check state before acting. Never blindly retry a start. Give a concise receipt with the account, threshold, interval, used/maximum, whether new grants are included, local start and expiry (`startedAt` and `sessionExpiresAt` in Unix seconds), or explicitly no expiry for forever. `expiresAt` refers to a card. Include how to stop with `codex-guard stop`. Mention if notifications are off. Do not claim that monitoring continues after expiry, app exit or reboot.
5. `codex-guard stop` also cancels a pending confirmation. It cannot undo a dispatched request. Verify the result. `shutdown` exits an idle headless service. Never clear pending markers, retry an unconfirmed redemption or renew a completed session on your own.
