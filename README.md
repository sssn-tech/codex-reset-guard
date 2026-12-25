# Codex Reset Guard · Codex 额度守护

[English](README.en.md) · [使用手册](docs/guide.zh-CN.md) · [贡献指南](CONTRIBUTING.md) · [隐私与安全](SECURITY.md) · [MIT](LICENSE)

Codex 跑长任务时，不必一直盯着剩余额度。你决定守护多久、最多用几张卡。只有剩余额度低于你设定的阈值，守护才会自动使用重置卡。

**自带独立 CLI，只用终端就能运行，无需安装或打开守护面板。** 也可以在 macOS 菜单栏查看进度，或让 Codex Agent 推荐一套方案，等你确认后再开启。这是一款非官方工具。

[下载独立 CLI](https://github.com/sssn-tech/codex-reset-guard/releases/download/v0.7.1/codex-reset-guard-0.7.1-cli-macos-arm64.zip) · [下载桌面版](https://github.com/sssn-tech/codex-reset-guard/releases/download/v0.7.1/codex-reset-guard-0.7.1-macos-arm64.zip) · [所有版本](https://github.com/sssn-tech/codex-reset-guard/releases)

<p align="center">
  <img src="docs/images/walkthrough-zh.gif" width="900" alt="模拟演示。点击开始守护，额度从 12% 降到 4%，低于 5% 阈值后自动兑换 1 张卡，额度恢复到 100% 并结束本轮守护。">
  <br>
  <sub>模拟演示 · 剩余 5% 时继续等待，降至 4% 后自动用卡。额度恢复到 100%，本轮已用满 1 张，守护结束。</sub>
</p>

> [!IMPORTANT]
> **重置卡一旦使用便无法撤销。** 默认配置为剩余严格低于 5% 触发、每 60 秒查询、守护 8 小时、最多用 1 张卡。本轮期间新发的卡同样计入原始上限。工具不会购买额度，也不会在退出或重启后自动恢复守护。

## 快速上手

需要 **macOS 14 或更高版本**、系统 Python 3 和支持重置卡的 Codex CLI。请先用 ChatGPT 账号登录 Codex。预编译包适用于 Apple Silicon，从源码构建还需 Xcode 命令行工具。

### 只用终端

独立包包含命令行工具 `codex-guard` 和后台服务 `codex-guardd`。把两个文件放在同一目录即可。开启后，关闭启动守护的终端也能继续轮询。**自动用卡前仍会检查本机是否有受支持的 Codex 进程在运行。**

<p align="center">
  <img src="docs/images/cli-zh.gif" width="900" alt="独立 CLI 模拟演示。先只读查询额度，输入 YES 确认开启守护，查看后台轮询与已用卡数，最后停止守护。JSON 仅展示部分字段。">
  <br>
  <sub>模拟演示 · <code>headless: true</code> 表示守护在无窗口模式下运行。命令返回 JSON，方便脚本和 Agent 读取，图中仅展示部分字段。</sub>
</p>

下载独立包后进入解压目录。若从源码构建，先在仓库根目录运行 `make cli`，再进入 `build/cli`。

先执行只读查询，核对当前账号、剩余额度和可用卡数。

**至少有 1 张可用卡才能启动。** `--max` 可选 1 到 `maxSelectable`。没有卡时，新卡到账后再刷新即可。

```sh
./codex-guard refresh
```

要允许自动用卡，运行下列命令，核对账号与本次规则后输入 `YES`。

```sh
./codex-guard start --threshold 5 --max 1 --duration 8h --interval 60
```

随时用 `./codex-guard status` 查看状态，用 `./codex-guard stop` 停止守护。已发出的兑换请求无法撤回。

独立版不发送系统通知。同一 macOS 用户下只运行一个守护服务。想改用桌面版时，先结束当前守护，再执行 `./codex-guard shutdown` 退出空闲服务。

### 可选桌面面板

习惯桌面界面时，可以直接下载桌面版，或在仓库根目录从源码构建。桌面应用使用本地临时签名，未经 Apple 公证。

```sh
make app
open "build/Codex 额度守护.app"
```

打开面板只会查询账号、额度和卡数。右上角的铃铛可开启系统通知，图钉可将窗口置顶。默认关窗即停止守护。开启「关闭窗口后在菜单栏持续运行」后，关窗也会继续守护。

### 让 Agent 提议方案

如果想直接在对话里安排长任务，可以在仓库根目录安装本地插件。

```sh
codex plugin marketplace add "$PWD"
codex plugin add codex-reset-guard@local-reset-tools
```

在新对话里试试「用 `$reset-guard` 帮我安排今晚的长任务，尽量省卡」。Agent 会根据当前余量、卡数和任务时长，推荐一套完整方案并说明理由。你可以直接确认，也可以只改一项，例如「改成 4 小时」。每轮都要单独授权，结束后不会自动续期。

对话确认依赖 [Skill](plugin/skills/reset-guard/SKILL.md) 约定。同一 macOS 用户下的其他程序仍可直接调用本地控制接口，请只在信任的机器和 Agent 环境中使用。

## 守护规则与边界

- **何时触发**　取 5 小时与每周主额度窗口中较低的剩余比例，严格低于阈值才触发，等于阈值不动作。兑换前会再次核对账号、登录用户、实时额度和同一张卡。
- **何时再次确认**　存在[立即用卡风险](docs/images/confirm.png)、阈值高于 10%，或选择[永久守护](docs/images/forever.png)时，桌面面板会汇总风险并弹出一次确认，交互式终端也会在 `YES` 确认前列出对应提示。
- **预算与新卡**　启动前会重新查询账号，最多只能选当前可用张数。[没有可用卡时](docs/images/zero.png)，面板显示 0 张并禁用开始按钮。守护中途收到的新卡仍可使用，但不会增加本轮上限。例如上限为 2 张，已用 1 张，即使又收到 3 张，本轮最多再用 1 张。
- **何时停止或锁定**　达到张数上限、到期、换号或无法确认额度回升时停止。兑换结果不明时锁定用卡，不自动重试。请用原账号核对官方记录后再手动解锁。
- **使用限制**　同账号的其他设备也可能消耗额度，守护无法区分具体对话。断网、休眠、短时间内大量消耗额度或服务端拒绝兑换，仍可能导致任务中断。

[完整操作与命令手册](docs/guide.zh-CN.md) · [本地历史示例](docs/images/history.png) · [版本记录](CHANGELOG.md) · [测试与打包](CONTRIBUTING.md)
