# BEYOND

**Reality is only the beginning.**

iPhone · iOS 17+ · 竖屏 · SwiftUI / ARKit / Metal

[构建记录](https://github.com/reikaa0721/BEYOND/actions/workflows/ios.yml) · [Windows 安装与真机检查](Docs/Install.md) · [技术说明](Docs/Architecture.md)

### 第一次打开

在 INWARD 中正视屏幕，测量屏幕亮区宽度，在右上角设置中输入毫米数并校准中心。保持手机不动，缓慢左右探头。轻点画布可隐藏控件，再点恢复。打开左下角世界菜单，在金色长廊、环行星和蓝色深井间切换。

点 OUTWARD 保留当前世界与时间。对准纹理丰富的墙面或地面，缓慢扫动直到定位完成，轻点已识别平面。入口直径约 1.04 米，建议先离墙 1.5 至 2 米。换到 RIFT 可滑动并在抬手处打开裂隙，ABYSS 限水平面，DISTORTION 折射相机画面。返回 INWARD 或进入后台会释放锚点。

请留意周围环境，不要边走边看屏幕。拒绝相机权限后可用拖动或倾斜预览。有 Metal 限制时只提供可拖动的简化速写，不能放置 AR 入口。设备端不持久化相机、面部或运动数据。诊断报告只在主动分享时导出。

### 构建与验证

公开仓库的工作流使用标准托管 macOS Runner。推送 main 或手动运行 BEYOND iOS，下载同一运行的 Evidence 和 BEYOND-iPhone。只有成功打包的运行才会提供未签名 IPA，请根据对应 SHA256SUMS 核对文件。版本号 1.0.0，构建号取自 Actions 运行序号。免费个人签名有有效期限制。

工程由 project.yml 生成，App 内无外部运行时依赖。参考 Scripts/setup.sh、test.sh、package.sh。单元测试采用 Release 优化并为模拟器打开 ENABLE_TESTABILITY，真机包不启用可测试性。模拟器注入仅验证明确标记的确定性路径。传感器、交互方向、GPU 帧率及安装需按真机清单另行验收。

Linux 上可运行 `bash Scripts/portable.sh` 复核算法。该脚本使用固定版本的 kvSIMD 兼容层，提取共享状态与 PCM 生成函数进行 SwiftPM XCTest。`python Scripts/study.py` 用 EGL 和 GLSL 移植做离屏视觉研究，需要 moderngl、numpy、Pillow。两者都不代表实际 iOS 运行。
