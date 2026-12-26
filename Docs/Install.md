# 用 Windows 安装 BEYOND

适用于运行 iOS 17.0 或以上版本的 ARM64 iPhone。使用 **AltStore Classic** 和自己的免费 Apple 账户。准备一根能传输数据的 USB 线、联网的 Windows 电脑和一部可开启开发者模式的 iPhone。单位管理的设备可能不允许侧载。

仓库产物是供个人重签的 Release IPA。原始包标识符为 `studio.beyond.window`，没有可供这台 iPhone 使用的开发签名和描述文件。AltStore 会使用个人开发证书和设备描述文件重新签名，安装后的标识符可能变化。无需付费 Apple Developer Program。以下步骤依据官方文档整理，**Windows 安装、重签和真机运行都需在目标设备验证**。

## 下载与校验

1. 登录 GitHub，进入 [BEYOND 的 Actions](https://github.com/reikaa0721/BEYOND/actions/workflows/ios.yml)。选择与发布提交一致且成功的运行，记下提交、运行号和构建版本。下载含 IPA 的 Artifact。如果已提供直接下载的 IPA，可跳过解压外层 ZIP。
2. 在 Windows 解压 Artifact 外层 ZIP，保留里面的 `.ipa` 完整。打开 IPA 所在目录，右键选择「在终端中打开」，用 PowerShell 运行下面的命令。将整串 64 位十六进制与该次构建的 SHA-256 记录逐位核对。若不匹配，请重新下载并核对提交。此校验只适用于重签前的文件。

   ```powershell
   Get-FileHash -Algorithm SHA256 -Path .\*.ipa | Format-List Path, Hash
   ```

3. 把校验过的 IPA 放到私人网盘或 iCloud Drive，在 iPhone 的「文件」中下载到本地。也可以直接在手机上下载同一次构建的 Artifact，在「文件」中轻点 ZIP 展开。不要解压 IPA 本身。

## 首次安装 AltStore Classic

1. 按 [AltStore 官方 Windows 安装页](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) 准备最新版 iTunes 和 Windows 版 AltServer。当前安装页指定 Microsoft Store 的 iTunes，并注明 PC 不再需要 iCloud。旧版本说明可能不同，以当前安装页和所用 AltServer 的要求为准。
2. 解压官网下载的 AltInstaller 压缩包，运行 `Setup.exe`。从开始菜单以管理员身份运行 AltServer，按提示允许它访问受信任的专用网络，确认任务栏托盘出现菱形图标。
3. 用 USB 连接并解锁 iPhone，在两端确认信任，按提示在手机输入锁屏密码。登录 iTunes，选中手机，在「摘要」下启用「通过 Wi-Fi 与此 iPhone 同步」并应用。首次安装时保留 USB 连接。
4. 点击托盘 AltServer 图标，选 **Install AltStore**，再选这台 iPhone。在官方软件中按提示登录自己的 Apple 账户，完成验证。不要把密码、验证码、签名证书或描述文件上传到仓库、工单或聊天。等待安装成功。如果系统提示撤销其他开发证书，先确认对其他侧载应用的影响。
5. 在 iPhone 上打开「设置 → 通用 → VPN 与设备管理」，选择自己的开发者账户完成信任。打开「设置 → 隐私与安全性 → 开发者模式」，按系统提示重启、解锁并确认。只信任自己的开发者身份。
6. 启动 AltStore Classic，允许本地网络访问，在 Settings 登录同一个账户。保持电脑上 AltServer 运行，让手机与电脑处于同一受信任的 Wi-Fi，或继续 USB 连接。

## 安装 BEYOND 与续签

在 AltStore Classic 打开 **My Apps → ＋**，从「文件」选择刚才的 IPA。等待重签安装，确认 My Apps 出现 BEYOND 和有效期，再从主屏幕启动。初次使用相机时允许访问。使用前置追踪时竖握手机正对面部，转至后置模式前先确认周围没有障碍物。

免费账户侧载应用一般 **7 天到期**，同一设备通常最多同时启用 3 个侧载应用，AltStore 本身占用一个名额。建议每周提前在电脑运行 AltServer，手机与电脑联网后打开 My Apps，点 **Refresh All**，确认有效期延长。若 AltStore 本身已过期，可用同一账户经 AltServer 再安装，再刷新 BEYOND。更新时先保留诊断和旧版本信息，使用同一账户选新 IPA 完成覆盖安装。[官方使用与续签说明](https://faq.altstore.io/altstore-classic/your-altstore)

| 现象 | 检查顺序 |
| --- | --- |
| 找不到 AltServer | 先改用 USB，解锁并确认 iTunes 可见设备。检查同一 Wi-Fi、本地网络权限和 Windows 防火墙的专用网络授权，避开访客网络的设备隔离。 |
| 证书、App ID 或应用数量限制 | 核对账户、开发者模式、信任状态和有效期。名额不足时可在 AltStore 停用不常用的侧载应用，App ID 限额按软件提示等候恢复。 |
| 无法打开或验证完整性 | 核对系统版本和 SHA-256，确认通过 AltStore 完成重签。检查联网、开发者信任与证书期限，记录完整报错和发生阶段。 |
| 相机未授权或仍为预览 | 在「设置 → 隐私与安全性 → 相机」允许 BEYOND，返回前台。检查设备能力与状态提示，避开逆光、纯白墙、反光地面和快速移动。 |
| 没有声音或触觉 | 检查应用的声音设置、媒体音量、静音模式、系统触觉和蓝牙输出。用耳机复测空间方向。 |

## 真机验收单

每格默认 **待验证**。请分别记录通过、失败、不适用及原因。模拟器或云端构建通过不能替代这些检查。

- [ ] 写下 iPhone 型号、iOS 版本、构建号、提交、安装时间与 SHA-256。确认重签安装、首次引导和授权可完成。
- [ ] 从应用切换器划掉后连续冷启动 5 次。每次确认画面和控件都可用，无持久黑屏或退出。
- [ ] 在设置中填入用直尺量取的屏幕亮区宽度，正对屏幕轻点「校准中心」。INWARD 中保持屏幕不动，双眼距屏幕约 30–40 厘米，向左右、上下缓慢移动头部。近远景相对位移应不同，原本被挡住的部分会显露。遮住再露出面部，检查恢复时是否突跳。
- [ ] 分别选择 INFINITY、COSMOS、ABYSS，检查透视、颜色、动态细节和音色。切至 OUTWARD 后检查当前世界是否保留。
- [ ] 在明亮且有纹理的墙面和地面缓慢扫描，分别放置入口。从侧面观察内部视差，向两侧平移后回到原位，检查边界漂移、深度和闪烁。测试裂隙、深渊与扭曲。保持站位安全。
- [ ] 支持场景深度时，将物体放在摄像头和入口之间，确认前景遮挡。无深度能力时记录设备与降级表现。
- [ ] 双模式连续往返 10 次，切后台、锁屏再返回，检查摄像头重启、重新放置和音频恢复。拒绝相机权限再启动，核对替代体验，重新授权后复测。
- [ ] 连续体验 10 分钟。记录低电量模式、环境温度、发热、明显卡顿、闪烁、卡死或崩溃，以及可获取的真实帧时间。主观流畅感无法证明稳定 60 FPS。
- [ ] 轻点右上方滑杆图标，打开设置，选择「分享诊断报告」并保存。核对版本与能力信息，确认没有相机画面或人脸数据。用耳机检查转身时声源方向和模式切换时的触觉。

## 用 Windows 收集崩溃资料

1. 记下异常的本地日期、时分秒与时区、上一个动作、所在世界和模式、出现频率。应用还能运行时先保存诊断。若失败发生在重签阶段，记录 AltStore 错误码与软件版本。
2. 在 iPhone 打开「设置 → 隐私与安全性 → 分析与改进 → 分析数据」。查找时间对应的 `BEYOND-…ips`。如果被系统突然终止，同时查找对应的 `JetsamEvent-…ips`，确认其中是否涉及 BEYOND。没有记录时说明情况，卡死时可补充操作步骤及持续时长。
3. 打开记录，点击分享，保存到「文件」并通过仅本人可访问的网盘下载到 Windows。保留原始文件与该提交的构建产物，便于使用匹配 UUID 的 dSYM 符号化。重建版本的 dSYM 可能不匹配。
4. 分享前检查副本并移除个人标识、账户、路径及无关应用信息。保留异常、调用栈、二进制 UUID 和构建号。系统日志可能含其他应用信息，请避免公开上传原始日志。复测修复时保存新提交、校验值和同一条复现路径的结果。

参考 [Apple 崩溃与设备诊断](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs) 和 [内存压力终止报告](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports)。
