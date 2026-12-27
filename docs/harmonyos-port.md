# Alma 鸿蒙原生客户端：iOS 对齐与持续构建计划

制定日期：2026-12-26（UTC+8） · 目标分支：`harmonyos` · 状态：P1/P2 进行中。[0.1.0（5）](../harmonyos-native/README.md) 已新增消息操作与原生富文本。第 4 号包用户确认列表和收发正常；第 5 号包覆盖升级和启动已验证，用户确认免扫码恢复和长按菜单正常。消息写操作真机回归、断网恢复及 iOS 全量对齐仍待验收。

## 1. 目标和基线

以 `ios-native/project.yml` 的 **1.69 (1)** 和上游 `7b68edf3d0016c43acff8acc9d586bf189db0001` 为首个对齐点。版本号不足以区分当日源码，复测必须带 SHA。先在鸿蒙手机上连接运行 Alma 的 Debian 主机，完成「配对 → 选项目/会话 → 发送 → 流式接收 → 断线恢复」。模型、工具、文件访问与 Agent 仍在电脑执行。不是把 iOS 工程直接编译为 HAP，也不是用 WebView 套桌面网页。

行为、信息层级、排版和操作路径以 iOS 为准，Android 用于核对协议和平台差异。鸿蒙用 ArkTS、ArkUI、Stage 模型，在新目录 `harmonyos-native/` 独立实现；不改桌面 MyGo UI，不引入已退役的 React/Electron 界面。保留根目录 MIT 声明；分发前单独审核图标、品牌、字体和依赖授权，标明非官方移植。

### 首次同步记录

- `origin` = `WBigHead974/alma`，`upstream` = `yetone/alma`。克隆时 `origin/main` 为 `5e3ffa425`；本地 `main` 和 `harmonyos` 已快进至上述上游提交。4 个提交中，涉及 `ios-native/` 的变动有 5 个应用文件、3 个测试文件。
- `7b68edf3d` / `postmortem/593-settings-redrew-the-list-behind-it.md`：打开设置不应使底层长会话列表整页重绘。鸿蒙不照搬 UIKit 分窗，改以页面状态隔离和列表稳定性验收。准备 500 条会话，冷热启动分开，重复开关设置 10 次，记录重建次数、帧耗时、滚动位置，要求无全列表重建、无跳位。**已纳入基线，未实现、未实测**。
- 同批 `server-go/` 配额变更需要核对移动端展示，不能只凭提交标题跳过；桌面专有绘制优化不直接移植。首包须覆盖整个基线，不仅是上述增量。

## 2. 工作拆分与验收顺序

| 阶段 | 参考源码和实施内容 | 交付和退出条件 |
| --- | --- | --- |
| P0 工程与对齐清单 | 对照 `ios-native/Alma/{App,Design,Threads,Settings}`、`AlmaTests`、`AlmaUITests`；建 Stage 工程、模块边界、路由、主题、中英日资源、模拟后端和独立版本号。 | 输出首个未签名调试 HAP、工具链记录、页面对照表。空态/错误态/长列表/设置开关有测试；模拟数据不算联通。 |
| P1 连接与协议 | `Pairing/PairingLink.swift`、`Relay/`、`Networking/Backend.swift`、`shared/lib/relayE2E/`。先用测试向量验证协议，再做粘贴与扫码、可信设备存储、健康检查、移除和切换主机、中继与局域网重连。 | 用独立测试实例验证 E2E 配对、`/api/health`、读取会话；覆盖无效链接、撤销、重启、非根路径自建中继、断网与恢复，不得自动降级。分别记录直连与中继结果。 |
| P2 可日用聊天 | `Networking/{AlmaAPI,ThreadSocket}.swift`、`Threads/`、`Chat/`、`Markdown/`。项目/会话搜索、新建、历史加载、模型选择、收发、停止、重试、代码块、复制、草稿。 | 同一测试主机与 iOS 对照；重进会话、断线、重连、乱序和重复事件下不丢消息、不重发、不串主机；退出后恢复正确。此阶段交付第一版可用聊天客户端。 |
| P3 开发工作流 | 对照 `Agents/`、`Boards/`、`Lead/`、`Legion/`、`Personal/`、`Artifacts/`、`Networking/Handoff*.swift`。适配 herdr 会话、任务看板、提问、工具审批、文件差异、终端和远程屏幕。 | 先只读，再开放交互。批准、拒绝、过期和重连操作只作用于指定主机和任务；终端测中文、组合键、缩放；无屏幕服务器隐藏远控，未授权不发输入。 |
| P4 移动系统能力 | 对照附件、语音、`ios-native/AlmaShare`、`AlmaWidgets`、`Shared/`。适配系统选择器、听写、分享、服务卡片、通知与点击路由，评估折叠屏及平板。 | 真机测拒权、取消、多文件、前后台、锁屏、进程退出、冷启动和多主机跳转。对 Apple 专有能力记录等价替代、限制或待支持原因。 |
| P5 对齐验收与维护 | 每个 iOS 入口记录「参照 SHA/页面/动作/正常态与异常态/鸿蒙对应页/自动化用例/真机证据/差异」。 | 对照 iOS 截图与操作录像复核浅深色、字号、长内容、键盘避让、返回手势和流畅度；每项注明已验证、待验或明确差异，不用编译通过替代功能对齐。 |

## 3. 首版技术约束

- **分层**：页面与状态 → 会话/设备/任务服务 → 统一 Backend（普通请求、流式请求、Socket、关闭）→ 直连或加密隧道。按设备隔离缓存、在途请求和订阅。先以测试替身与独立测试主机验证，不读写日常会话库，不把本机 API 端口裸露到公网。
- **安全**：优先用系统安全存储与标准加密接口，按 `shared/lib/relayE2E/{client,frames,session}.test.ts` 和 iOS 既有实现验证互操作；测试数据均为合成数据。配对信息不得进入日志、构建物或源码。禁止跳过证书校验或把握手失败改为明文。仅具备幂等标识且服务端支持时才自动重试写请求。
- **会话一致性**：遵循 `CLAUDE.md`、`shared/lib/threadStateLedger.ts`、`ios-native/Alma/Chat/ThreadLedger.swift` 和 `postmortem/011-thread-state-snapshot-clobber.md`、`364-sent-bubble-floats-in-twice.md`。请求前记录快照时点，实时写入记账；仅有删除标记或足够新的服务端快照才能移除消息。缓存只更新元数据，切换会话后重新取历史；路径以合并后消息为准。用 sendKey 稳定行标识，重置事件不当作生成完成。移植 RowKeys、DeltaGap、ThreadLedgerOrder 等测试；涉及共享规则时保留原测试并跑 `shared/lib/threadStateLedger.test.ts`。
- **权限与推送**：声明联网权限；根据扫码方案决定是否需相机权限，录音按需申请，优先系统文件选择器。拒权可用粘贴和文字输入。现有 `server-go/internal/mobilepush/`、`electron/mobile-push.ts` 需评估鸿蒙平台识别、服务端投递、撤销和去重；不能把 APNs/FCM 配置当作 Push Kit。未具备应用身份、服务开通和发送端适配时只报告前台能力，不承诺离线到达。
- **工具链**：本机 `/mnt/data/HarmonyOS-SDK/6.1.0.818/command-line-tools` 有 `bin/hvigorw`、`bin/ohpm`、内置 Node、HDC；`sdk/default/sdk-pkg.json` 标注 API 23，SDK 6.1.0.105。已见 WebSocket、Asset、CryptoFramework 类型声明，不代表运行通过。先以 API 23 验证编译，再按目标手机系统、实际调用接口和兼容分支确定最低 API，未实测不声明最低版本。参考 [华为 SDK](https://developer.huawei.com/consumer/cn/sdk/) 和 [Alma 移动端指南](https://alma.now/docs/zh/guide/mobile)。

## 4. 今后如何同步、判断影响并构建

`upstream/main → 本地 main → origin/main` 是上游镜像路径；`main → 集成候选 → harmonyos → 鸿蒙 HAP` 是移植路径。`main` 不放鸿蒙代码、工作流、版本记录或本计划。`harmonyos` 长期保留上游历史，不反向合回 main，不自动沿用仓库的官方发布脚本。

1. **触发与预检**：每次手动同步或获授权的定时任务先读取远端，检查工作树、分支和上一次记录。`git fetch --no-tags origin main`、`git fetch --no-tags upstream main`；本地及 Fork 的 main 都必须是目标上游 SHA 的祖先。若有独立提交、冲突、未提交修改或历史被改写，停止并报告，不强推、不硬重置、不自动清理。仅用 `git merge --ff-only upstream/main` 更新本地 main；获推送授权后才更新 Fork。整个批次固定目标 SHA，避免中途上游移动。
2. **差异范围**：记录最后审阅、最后集成及最后成功构建各自的上游 SHA。首次无成功构建记录时必须全量验证。以后用 `git log --oneline <已集成SHA>..<目标SHA>` 及 `git diff --name-status -M <已集成SHA> <目标SHA>` 检查整个区间和重命名前后路径；同时复查上次未完成项。不能只看最新一条提交、只比较两个已同步的 main，或用失败批次覆盖成功记录。
3. **影响判定**：`ios-native/**`、`android-native/**` 直接触发，即使只改测试也检查并重构建；`shared/**`、`relay-server/**`、`electron/**`、`server-go/**`、`desktop-native/**` 中的配对、网络、权限、API、消息事件、推送、设备、终端、远控、共享资源或依赖变化同样触发。其他路径也看完整清单；拿不准时按相关处理。纯桌面且已确认无影响则仅同步 main 并保留审阅记录。
4. **集成与移植**：有移动变更时从 `harmonyos` 建临时 `sync/harmonyos-<短SHA>` 候选，合并固定的 main 快照，保留依赖关系。逐项写出「上游行为变化 → 鸿蒙实现或无需改动的依据 → 回归用例」。合并 Swift/Kotlin 不会更新 ArkTS。遇冲突或协议不兼容时保留候选并报告，不覆盖稳定分支。
5. **构建门槛**：P0 建好工程后固定工具链、锁文件和构建入口。在隔离环境按锁文件安装依赖，执行静态检查、单测、协议回归和 Hvigor `assembleHap`，检查实际输出为新生成、非空、版本正确的 HAP，计算 SHA-256。每次受影响批次即使无需改 ArkTS 也重新构建。版本号单独管理，分配递增 `versionCode`；产物名建议 `Alma-HarmonyOS-<版本>-<构建号>-<源码短SHA>-unsigned.hap`。确切构建参数和输出位置以 P0 实跑为准。
6. **交付与回退**：记录目标上游 SHA、鸿蒙源码 SHA、工具链、变更清单、构建号、校验值及静态/编译/模拟器/真机四类结果。失败保留上一个可用包及成功基线，下一批重试。通过后将 `harmonyos` 快进至同一已测候选，不能用未经构建的另一个合并结果替代。签名、安装、分发、GitHub 写入另行授权；未签名包不是可安装交付。若真机待验，包只标记为候选。

建议先用本机手动任务跑通一次，再授权自动化。若 main 必须保持纯镜像，定时入口应放在仓库外的受控调度器，不依赖只存在于非默认分支的 GitHub Actions 定时工作流。限制并发为每仓库一批；不使用上游官方发版标签、密钥和发布目标。本文不代表已启用调度或 CI。
