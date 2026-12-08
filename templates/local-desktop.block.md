<!-- agent-kit:local-desktop:begin -->
## 本机浏览器和桌面

做浏览器任务之前，先运行 `ego-browser skill`，并按它这次打印的内容做。不要把浏览器命令写死。ego lite 升级之后，或会话被压缩之后，再运行一次 `ego-browser skill`。

按这个顺序退，用第一个当前会话里真正能用的：

1. `ego-browser`
2. `cua-driver`，只操作桌面图形界面，不用 Agent 自带的 computer use
3. 无头 Playwright
4. 当前会话自己的内置浏览器。Orca 里按 worktree 隔离的浏览器用 `orca snapshot`、`orca click`、`orca fill`
5. 上面都不可用时，在结果里写明浏览器验收没做

缺任何一项都不要报错，也不要自动安装。
<!-- agent-kit:local-desktop:end -->
