# BEYOND

**Reality is only the beginning.**

iPhone · iOS 17+ · 竖屏 · SwiftUI / ARKit / Metal

[下载个人重签版](https://github.com/reikaa0721/BEYOND/releases) · [Windows 安装与真机检查](Docs/Install.md) · [技术说明](Docs/Architecture.md) · [构建记录](https://github.com/reikaa0721/BEYOND/actions/workflows/ios.yml)

## 从一束光开始

在 PRISM 中慢慢横拖，让晶体的棱面掠过中央光束。长按半秒，晶体会分解，再长按让它聚合。左下角可以换世界，右上角设置中可以重置当前世界。发现隐藏事件后，世界列表会在未选中的对应世界旁显示星光。

| 世界 | 试一试 |
| --- | --- |
| PRISM · 棱镜 | 横拖对齐光束，竖拖改变倾角，长按拆解或聚合。 |
| BLOOM · 花园 | 轻点或划动播种，试着种出八朵花并长按。花园保存最近十二颗种子。 |
| INFINITY · 长廊 | 拖动折叠门框，长按打开暗门。 |
| COSMOS · 星轨 | 拨动星环，长按看日食。 |
| ABYSS · 深海 | 轻点发出声呐，间隔半秒连点三次寻找回声。 |

在 INWARD 中正视手机，用直尺量取屏幕亮区宽度，在设置中输入毫米数并校准中心。保持手机不动，缓慢左右探头。捏合改变缩放，双击复位角度和缩放。使用设置中的「隐藏控件」进入全屏，轻点恢复。

## 把花园放在墙上

点 OUTWARD 保留世界和进度。对准纹理丰富的墙面或地面，缓慢扫动，定位完成后轻点放置。入口默认直径约 1.04 米，建议先离墙 1.5 至 2 米。捏合改变入口大小，拖动边缘移动入口，伸指在入口中央继续玩。

- 在 RIFT 模式下沿同一平面划出一条线。拉动裂隙边缘改变宽度，双击关闭。
- ABYSS 只接受低于相机的水平面。DISTORTION 可选择引力、波纹或漩涡，在入口中拖动改变中心。
- 每次保留一个入口。返回 INWARD 或进入后台会释放锚点。世界状态保留在本机，摄像头画面、面部和传感器数据不写入存档。

请留意周围环境，避免边走边看屏幕。拒绝相机权限后可用触控或倾斜预览。Metal 不可用时显示简化速写。上述两种降级体验都不能放置真实 AR 入口。诊断报告只在主动分享时导出。

## 构建与验证

公开仓库使用标准托管 macOS Runner，锁定 Xcode 26.3、iOS SDK 和模拟器运行时 26.2、XcodeGen 2.44.1。版本号 1.1.0，构建号取自 Actions 运行序号。推送 main 或手动运行 BEYOND iOS。真机包、两台模拟器的测试及独立冷启动检查分开执行。下载发布页的未签名 IPA 后请按 SHA256SUMS 核对文件，随后用个人账户重签。

工程由 project.yml 生成，App 无外部运行时依赖。模拟器测试使用 Release 配置并打开 ENABLE_TESTABILITY，真机 Release 包不启用可测试性。传感器、交互方向、发热、帧率及安装需按真机清单另行验收。

Linux 上可运行 `bash Scripts/portable.sh` 复核算法。该脚本使用固定版本的 kvSIMD 兼容层，提取共享状态与 PCM 生成函数进行 SwiftPM XCTest。`python Scripts/study.py` 用 EGL 和 GLSL 移植做离屏视觉研究，依赖版本见脚本开头。两者均无法验证 iOS 运行效果。
