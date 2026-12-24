# Contributing · 贡献指南

Issues and pull requests in English or Chinese are welcome. Please use simulated accounts. Do not include raw logs, private identifiers or real account screenshots. See [SECURITY.md](SECURITY.md) for sensitive reports.

## Local checks

Use macOS 14+, Xcode Command Line Tools and system Python 3. Tests and builds require no Codex login, token or live reset credit.

```sh
make check
GUARD_TEST_FULL_MINUTE=yes make test
```

`make check` checks the manifests and local links, runs the Swift suite and an isolated CLI test, and builds the app and command-line binaries. The extended test waits a real minute with a five-minute poll interval, then reads the expiry receipt before issuing another command. CI uses the extended test. To rebuild just one target, run `make app` or `make cli`. Use a separate checkout if you already run a guard from your build directory.

| Location | Responsibility |
| --- | --- |
| `plugin/Sources/Policy.swift` | Quota windows, eligible cards, immutable session cap and duration |
| `plugin/Sources/Monitor.swift` | Scheduling, rechecks, stop conditions and lifecycle events |
| `plugin/Sources/Client.swift`, `History.swift` | Codex subprocess, pending request journal and history |
| `plugin/Sources/Service.swift`, `Control.swift` | Shared service, per-user socket and JSON commands |
| `plugin/Sources/Panel.swift`, `Launch.swift`, `Notifications.swift` | Optional macOS interface |
| `plugin/codex-guard`, `plugin/skills/reset-guard/` | CLI and agent instructions |
| `tests/` | Mock clients, regression cases and screenshot fixtures |

Keep the threshold comparison strict. Never raise the original cap or extend a session implicitly. Check login, quota, identity of the credit and expiry again before redemption. Do not retry an uncertain redemption. Add regression tests for behavior changes and update both user-facing languages.

To refresh public screenshots, run `make previews` and review the diff. It uses an invented account in `tests/Preview.swift`. With FFmpeg 7+ installed, run `make walkthrough` for the panel GIFs or `make cli-demo` for the terminal GIFs. The panel fixture accelerates polling and simulates one redemption. The terminal fixture shows commands and selected JSON fields from a simulated session. Neither renderer reads a live account.

## Packaging

From a clean Git checkout, run `make package`. The script builds from the committed tree, verifies the app signature and CLI, and writes source, app, standalone CLI and SHA-256 checksums under `build/release/`. Only the host architecture is built. The script does not publish, tag or upload anything. The desktop bundle uses local ad hoc signing.

Before tagging a release, check version consistency, review the changelog and run `GUARD_TEST_FULL_MINUTE=yes make check` in a fresh checkout. To verify downloaded files, run `shasum -a 256 -c SHA256SUMS` in the directory containing all three archives.

## 中文速览

- 可用中文或英文提交问题。请阅读[隐私与安全说明](SECURITY.md)，避免上传个人信息。
- 在干净的工作目录运行 `make check`。完整到期测试运行 `GUARD_TEST_FULL_MINUTE=yes make test`。两者均使用模拟账号。
- 修改用卡规则时请覆盖换号、过期、原始张数上限、确认与未知结果。UI 改动请同步中英文，并用 `make previews` 生成示例图。更新动图需准备 FFmpeg 7 或更高版本。用 `make walkthrough` 生成面板演示，`make cli-demo` 生成独立 CLI 演示。
- 在已提交且没有未提交修改的 Git 仓库运行 `make package`，产物位于 `build/release/`。脚本只在本地构建，不会自动发布。
