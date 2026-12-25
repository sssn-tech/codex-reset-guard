# Changelog

## 0.7.1

- Block new sessions when the account has no verifiable reset credits. The panel and menu bar disable Start, and the panel shows zero for an empty inventory.
- Limit the session selector and CLI to the current usable count. Recheck before starting and after confirmation to catch changes on other devices.
- Expose `maxSelectable` in CLI JSON and report `no_resets` or `invalid_maximum` before enabling a session. The Skill respects these checks.
- Keep the original cap for running sessions, including newly granted credits.

## 0.7.0

- Guard sessions default to 8 hours. Custom and permanent sessions use the same fixed per-session credit cap, including credits granted after startup.
- Added a standalone macOS CLI service, an optional bilingual desktop panel, a menu bar control and opt-in notifications.
- The Codex Skill proposes a complete plan and asks for one explicit approval per session. The CLI can bind approval to the verified login.
- Set the minimum threshold to 2%. The panel asks for confirmation for thresholds above 10%, immediate redemption or permanent monitoring.
- Added account-scoped recovery for unconfirmed requests, history preflight checks and immediate session termination when a manual refresh detects an account change.
- Added isolated tests, example screenshots and separate source, desktop and CLI packages.

[中文使用手册](docs/guide.zh-CN.md) · [本版复核记录](docs/review-0.7.0.zh-CN.md)
