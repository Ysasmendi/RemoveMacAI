# RemoveMacAI

[English](README.md) | 简体中文

关闭 Mac 上的 Apple Intelligence，并删除它下载的模型。每项更改在执行前都会先列给你看，之后也都可以撤销。应用免费、开源，界面支持简体中文。

此分支的所有功能均可免费使用，无需密钥、订阅或帐户。请使用本仓库的源代码构建应用。

## 安装

你可以从对应的 [CI 构建记录](https://github.com/Ysasmendi/RemoveMacAI/actions/workflows/ci.yml)下载测试通过的 `RemoveMacAI-macos-arm64`。解压下载的文件后，再解压其中的 `RemoveMacAI.zip`，将应用移到“应用程序”。

### 从源代码构建

在安装了 Xcode 命令行工具的 Apple 芯片 Mac 上，打开“终端”，进入本仓库的源代码目录，然后运行

```sh
tools/build-app.sh
```

请先将 `.build/RemoveMacAI.app` 移到“应用程序”，再开启自动化任务。如需使用 `removemacai` 命令，请在应用的 RemoveMacAI 菜单中选择“安装命令行工具…”。

## 使用

打开应用，点击“关闭 Apple Intelligence…”，查看更改列表，然后点击“应用”。macOS 会要求你在“系统设置” › “通用” › “设备管理”中安装一个描述文件，这一步只能由你自己点击。

想保留某项功能（例如写作工具或 Siri），在 Apple Intelligence 页面把它打开即可。保留的功能会保留它需要的模型，因此腾出的空间会少一些。

侧边栏的“显示更多工具”里还有：关闭分析数据和个性化广告、减少弹窗、调整访达和程序坞、关闭其他应用的后台项目、清理磁盘空间。

常用命令：

| 命令 | 作用 |
|---|---|
| `removemacai` | 显示 Apple Intelligence 的状态，然后将其关闭 |
| `removemacai status` | 显示每项功能的状态和模型大小 |
| `removemacai off --keep writing-tools` | 关闭 Apple Intelligence，但保留写作工具 |
| `removemacai on` | 重新打开 Apple Intelligence |
| `removemacai revert` | 撤销 RemoveMacAI 所做的全部更改 |

## 常见问题

**macOS 更新后会恢复原样吗？**
描述文件在更新后仍然有效。如果更新重置了其他设置，RemoveMacAI 会显示哪些设置没有应用，你可以重新应用。

**macOS 更新下载到一半停住了。**
RemoveMacAI 1.3.3 及更早版本安装的描述文件会导致这个问题：macOS 会反复重试被阻止的模型，在 Mac 保持唤醒的情况下大约持续 2 小时，之后才会安装更新（[#109](https://github.com/omlahore/RemoveMacAI/issues/109)）。请先更新到最新版本，并在更新 macOS 前至少 3 小时安装新的描述文件。已经开始的下载会继续重试旧地址，直到超时，重新启动也不会中断它。

**删除模型后，“储存空间”里仍然显示 Apple Intelligence。**
macOS 会按自己的安排删除这些文件，所以“储存空间”可能在一段时间内仍把它们计算在内。

**听写还能用吗？**
可以。听写是单独的设置，它的语音模型不会被删除。

**RemoveMacAI 会联网吗？**
所有功能均可离线使用。只有在你点击“检查更新…”或开启每周检查时，应用才会连接 GitHub 查询此分支的新版本。

## 自动化

在侧边栏打开“自动化”。你可以选择在 macOS 更新后自动恢复设置，或在每个星期日将你拥有的 Xcode 构建数据、设备支持文件、iPhone 和 iPad 更新文件以及旧版 macOS 安装器移到废纸篓。

在 macOS 27 或更高版本上，你还可以停止并清空个人知识图谱。此操作需要完全磁盘访问权限。应用会在每次登录时重新检查图谱。撤销后，macOS 可以重建图谱。

```sh
removemacai automation status
removemacai automation watch on
removemacai automation clean on
removemacai apply knowledge-graph
```

新安装时，这些功能默认关闭。用 `off` 代替 `on` 可关闭相应任务。用 `removemacai undo knowledge-graph` 可撤销对图谱的更改。旧脚本中的 `removemacai pro` 命令仍然可用。

## 系统要求

搭载 Apple 芯片的 Mac，macOS 26 或 27。

## 卸载

关闭所有自动化任务和每周更新检查，在应用中点击“全部撤销”或运行 `removemacai revert`，然后删除应用。

更多内容（完整功能列表、MDM 部署、iPhone 和 iPad 描述文件、工作原理）请看[英文说明](README.md)。遇到问题可以在 [Issues](https://github.com/omlahore/RemoveMacAI/issues) 里用中文反馈。
