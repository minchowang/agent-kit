# Cursor 定时评审

这是 Cursor Automations 的 cron 说明，贴在 `prompt.md` 前面。评审标准用 `prompt.md`，不要另写一套。

- 指定要读的仓库。cron 默认不绑定仓库，不指定就读不到代码。
- 关闭 Open pull request。官方说明里这个工具默认开启，只靠提示词挡不住。
- 不启用会改代码的工具。Bugbot Autofix 会再开一个 agent 去改 PR。Vulnerability Remediation 会扫描并提交补丁。这两项都不用于这次定时评审。
- 意见写在本次运行的输出里，供人处理。不合并，不发布。
- 一次只评配置里的一个目录。目录名写在说明里，下次运行再换下一个。
