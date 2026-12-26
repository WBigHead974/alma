# Alma for HarmonyOS · 非官方移植

这是对应 iOS 1.69 的早期 **离线交互原型**，不是可连接主机的客户端。参见[开发与上游同步计划](../docs/harmonyos-port.md)。

## 本地构建

在仓库根目录执行：

```bash
bash harmonyos-native/scripts/build.sh
```

已选工具链：Linux Command Line Tools 6.1.0.818、Hvigor 6.23.4、HarmonyOS API 23、Java 17、Python 3。可用 `HARMONY_TOOLS` 指向 `command-line-tools` 根目录，`JAVA_HOME` 指向 Java 17；脚本使用工具链内置的 Node 和 TypeScript。本阶段没有第三方应用依赖。工程没有签名配置；请勿提交证书、配对信息、用户配置及产物。

脚本先严格编译 `LocalChat.ts` 和 `AgentModels.ts` 并运行 Node 测试，再执行 Hvigor `clean` 和离线 `assembleHap`，最后核对 HAP 的 CRC、Ark 字节码、包名、版本和调试类型，并输出 SHA-256。目标文件：`harmonyos-native/entry/build/default/outputs/default/entry-default-unsigned.hap`。**未签名包不用于直接安装**。应用版本以 `AppScope/app.json5` 为准；`entry/oh-package.json5` 是 OHPM 模块版本，不是应用版本。

## 对照与验收边界

| iOS 参照 | 当前鸿蒙入口 | 待验或差异 |
| --- | --- | --- |
| `App/RootView.swift`、`Pairing/PairingView.swift` | 离线首页 → 设置 → 配对说明 | 仅展示说明，不读取配对码；正式版未配对时应进入配对页。 |
| `Threads/ThreadsView.swift` | 项目 / 最近、搜索、新建会话 | 内存示例；尚无 GTD、同步和列表性能验收。 |
| `Chat/` | 发送本人文本、会话预览、返回 | 不发网络请求，无 AI 回复；关闭进程后数据重置。接网前必须换成符合上游要求的消息账本。 |
| `Settings/SettingsView.swift` | 浅色与深色切换 | 中文首版，未做完整本地化、真机安全区和大字号验证。 |

人工验收：先搜索不存在的内容并清空，再从「工作」新建，连续发送两条相同消息；返回后检查项目归属、最近排序和搜索正文。切换深色，查看配对说明，然后逐级返回。实机或模拟器上实际完成这些操作前，不把它们标为通过。

## 增量适配记录

0.1.0 (2) · 上游 `7b68edf3d..c1492937c`：按 iOS `AgentLaunch.swift` 适配未安装、超时、空列表及出错说明；正在加载、已有模型或缺少有效诊断时不显示错误。设置中可展开离线示例，命令仅作文本展示。尚无真实 Agent 模型页和网络接入，WSL 环境处理由主机负责。Windows 快捷方式、路径修复无需在鸿蒙端重写。

## 维护

从仓库根目录运行 `python3 scripts/harmonyos-changes.py` 可离线检查当前本地 `upstream/main` 与鸿蒙已集成基线之间的变更。该命令本身不联网、不合并、不推送。`rebuild` 要求审查、适配并重建；`review` 不是跳过构建的许可。每日任务由维护者本机的 Alma 调度，不随仓库克隆自动安装。
