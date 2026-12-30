# MimicQQ · 拟态 QQ

工位聊天，无压摸鱼。把 QQ 变成 ChatGPT 风格的独立聊天窗口，也可以在 VS Code 编辑器里收发消息。后续计划支持 Excel 和邮件界面。

**基于官方QQNT，纯界面操作，安全无风险。**
MimicQQ 不登录账号、不直连 QQ 服务器、不注入客户端、不读写 QQ 进程内存。前端与桥接服务只在本机通信，登录和消息收发由官方 QQ 完成。

## 独立聊天窗口

按 **Ctrl+K** 搜索已加载的会话，点击标题标记群聊或联系人。支持置顶、筛选、翻阅历史和深浅色切换。

![MimicQQ 独立聊天窗口，使用虚构会话展示群聊与置顶功能](docs/chat.png)

### 快速开始

需要 Windows、Windows PowerShell 5.1、[Python 3.10+](https://www.python.org/downloads/windows/) 和 Edge 或 Chrome。建议安装 Python 时勾选添加到 PATH。独立窗口无需安装第三方 Python 包。

1. 下载并解压项目，打开已登录的官方 QQ，只保留一个主窗口并选中会话。
2. 双击 **`Chat.cmd`**，在左侧选择会话。切换会同步操作 QQ，可能将消息标为已读。
3. 核对会话名称，按 **Enter** 直接发送单行文字，最多 200 字。切换和发送期间请暂停打字。结果不确定时先核对 QQ，避免重复发送。

QQ 会停在屏幕右下角。按 **Ctrl+Alt+Q** 调回或收起，关闭聊天窗口后自动还原。异常退出可双击 `RestoreQQ.cmd`。

若会话列表为空，按 **Win+Ctrl+Enter** 开启讲述人，点进 QQ 后再按一次关闭。

## 可选 · 在 VS Code 里聊天

先关闭独立窗口。此入口需要 **Python 3.11+**。

1. 安装 [OneBot QQ · Native Chat](https://marketplace.visualstudio.com/items?itemName=LimeLisest.limelisest-napcat-qq) 扩展，在项目目录运行 `python -m pip install websockets==17.4`。
2. 双击 `VSCode.cmd`。在 VS Code 命令面板运行「QQ: 设置」，填写 `ws://127.0.0.1:3101` 和本次启动生成的 Token。请勿分享 Token。
3. 在官方 QQ 手动选中会话，再打开插件中的同名好友。回到控制台按 **Ctrl+C** 退出。

[实现方案与开发计划](PROJECT.md) · [MIT License](LICENSE)
