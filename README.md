# MimicQQ · 拟态 QQ

将QQ拟态为常用办公软件——工位聊天，无压摸鱼。目前支持chatGPT风味客户端、嵌入VScode。未来会拓展更多办公软件（Excel、邮件等）

**基于官方QQNT，纯界面操作，安全无风险。**
MimicQQ 不登录账号、不直连 QQ 服务器、不注入客户端、不读写 QQ 进程内存。前端与桥接服务只在本机通信，登录和消息收发由官方 QQ 完成。

## chatGPT风味聊天窗口

需要 Windows、Python 3.10+、Windows PowerShell 5.1 和 Edge 或 Chrome。

1. 打开并登录官方 QQ，只保留一个主窗口，选中一个会话。
2. 双击 **`Chat.cmd`**。在左侧选择会话，或按 **Ctrl+K** 搜索已加载的会话。

启动后 QQ 会停在屏幕外面。按 **Ctrl+Alt+Q** 调回或收起 QQ。关闭聊天窗口后自动还原，异常退出可双击 `RestoreQQ.cmd`。

切换会话会同步操作 QQ，可能标为已读。切换或发送期间会短暂聚焦于屏幕外的 QQ 窗口。

## 可选 · 在 VS Code 里聊天

先关闭独立窗口。安装 [OneBot QQ · Native Chat](https://marketplace.visualstudio.com/items?itemName=LimeLisest.limelisest-napcat-qq) 扩展，运行 `python -m pip install websockets==17.4`。

双击 `VSCode.cmd`，在命令面板运行「QQ: 设置」，填写 `ws://127.0.0.1:3101` 和控制台本次生成的 Token。先在官方 QQ 选中会话，再打开插件中的同名好友。按 **Ctrl+C** 退出桥接服务。
