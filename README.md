# Codex Reset Guard · Codex 额度守护

[English](README.en.md) · [使用手册](docs/guide.zh-CN.md) · [贡献指南](CONTRIBUTING.md) · [隐私与安全](SECURITY.md) · [MIT](LICENSE)

一款非官方的 macOS 工具。在 Codex 主额度低于你设定的百分比时，自动使用账号里已有的重置卡。可以使用菜单栏面板、独立命令行，或让 Codex Agent 先给出方案，等你确认后再开始。

<p align="center">
  <img src="docs/images/zh.png" width="320" alt="未开启守护时的中文面板，使用示例账号">
  &nbsp;
  <img src="docs/images/active.png" width="320" alt="守护中，显示轮询倒计时、本轮用卡数与剩余时长">
</p>

> [!IMPORTANT]
> **重置卡一旦使用，无法撤销。** 默认规则为剩余严格低于 5%、每 60 秒查询、守护 8 小时、最多 1 张。新发的卡也计入本轮上限。守护不会购买额度，也不会在退出后自动重启。

## 从源码开始

需要 macOS 14 或更高版本、Xcode 命令行工具、系统 Python 3，以及已用 ChatGPT 登录且支持重置卡的 Codex CLI。已在 Apple Silicon 上测试。下载源码后，在仓库根目录运行下列命令。

**桌面版**

```sh
make app
open "build/Codex 额度守护.app"
```

打开面板只查询当前账号。先核对邮箱、额度和卡数，再决定是否开始。点击右上角的铃铛可开启通知，图钉可让窗口置顶。默认关窗会停止守护，打开「菜单栏持续运行」后可以隐藏窗口。

**独立命令行**

```sh
make cli
./build/cli/codex-guard refresh
./build/cli/codex-guard status
```

上面两条查询命令不会启动自动用卡。若要开启，请在终端执行下面的命令，核对后输入 `YES`。已有守护正在运行时，手动查询不会暂停它。

```sh
./build/cli/codex-guard start --threshold 5 --max 1 --duration 8h --interval 60
```

使用 `./build/cli/codex-guard stop` 停止。桌面版和独立命令行共用同一份运行锁。纯命令行版没有窗口和系统通知。要改用桌面版，在会话结束后执行 `./build/cli/codex-guard shutdown`。

## 让 Agent 推荐参数

如果更喜欢在对话里操作，可以从仓库根目录安装本地插件。

```sh
codex plugin marketplace add "$PWD"
codex plugin add codex-reset-guard@local-reset-tools
```

在新对话里试试「用 `$reset-guard` 帮我安排今晚的长任务，尽量省卡」。Agent 会结合余量、卡数和任务时长给出一套建议。你可以确认，或只改一项，例如「改成 4 小时」。每轮需要明确授权，结束后不会自动续期。

对话确认由 [Skill](plugin/skills/reset-guard/SKILL.md) 约定。同一 macOS 用户下的程序可以直接调用控制接口。请只在信任的环境中使用。

## 守护如何判断

- **什么时候用卡**　取 5 小时和每周主额度窗口中较低的剩余值。等于阈值时不触发。兑换前再次核对账号、登录用户、额度和同一张卡。
- **什么时候要确认**　[可能立即用卡](docs/images/confirm.png)、阈值高于 10% 或选择[永久守护](docs/images/forever.png)时，面板会汇总风险并弹出一次确认。
- **新卡怎么算**　例如现在有 1 张，上限设为 2 张。用掉第一张并确认额度恢复后会等新卡。即使随后收到 3 张，本轮也只会再用 1 张。
- **什么时候停止**　达到张数上限、到期、账号切换或用卡后无法确认额度恢复。兑换结果不明时锁定，需用原账号核对，避免重复提交。
- **有哪些限制**　其他设备也可能消耗同一账号的额度。进程检测不能区分具体对话。断网、睡眠、快速消耗或服务拒绝都可能导致任务中断。

[完整操作与命令说明](docs/guide.zh-CN.md) · [本地历史示例](docs/images/history.png) · [版本记录](CHANGELOG.md) · [测试与打包](CONTRIBUTING.md)
