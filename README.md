# MimicQQ · 拟态 QQ

**工位聊天，无压摸鱼。**
把 QQ 包装成你的办公软件。
目前支持 ChatGPT 风味聊天窗口、VS Code 插件。后续计划支持 Excel 、邮箱等等。

**基于官方QQNT，纯界面操作，安全无风险。**
MimicQQ 不登录账号、不直连 QQ 服务器、不注入客户端、不读写 QQ 进程内存。前端与桥接服务只在本机通信，登录和消息收发由官方 QQ 完成。

## chatGPT 风味聊天窗口

![MimicQQ 独立聊天窗口，使用虚构会话展示群聊与置顶功能](docs/chat.png)

需要 Windows PowerShell 5.1、[Python 3.10+](https://www.python.org/downloads/windows/) 和 Edge 或 Chrome。建议安装 Python 时勾选添加到 PATH。

1. 下载并解压项目，登录官方 QQ，打开聊天页并只保留一个主窗口，无需预先选择会话。
2. 双击 **`Chat.cmd`**，启动后会隐藏官方 QQ 客户端，请勿退出 QQ 客户端进程。已选中的会话会继续显示。若未选中会话，可在 MimicQQ 的列表中选择或搜索会话。
3. 按 **Ctrl+Alt+Q** 可以临时显示或隐藏 QQ 客户端。如果遇到异常退出且官方 QQ 客户端仍被隐藏，可双击 `RestoreQQ.cmd`。

## VS Code 聊天插件

先关闭独立窗口。此入口需要 **Python 3.11+**。

1. 安装 [OneBot QQ · Native Chat](https://marketplace.visualstudio.com/items?itemName=LimeLisest.limelisest-napcat-qq) 扩展，在项目目录运行 `python -m pip install websockets==17.4`。
2. 双击 `VSCode.cmd`。在 VS Code 命令面板运行「QQ: 设置」，填写 `ws://127.0.0.1:3101` 和本次启动生成的 Token。请勿分享 Token。
3. 在官方 QQ 手动选中会话，再打开插件中的同名好友。回到控制台按 **Ctrl+C** 退出。

[MIT License](LICENSE)
