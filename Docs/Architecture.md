# 从手中窗口到现实入口

## 空间坐标

BEYOND 使用 SwiftUI 承载 MTKView。ARKit 提供姿态、相机帧、平面和可选深度。渲染器直接生成逐像素射线，单次 Metal 全屏绘制即可合成非对称视锥、透明入口与相机图像，无需另建 RealityKit 场景图。所有模式共用 World.metal、ViewState、相同动画时钟和原始音轨。

### INWARD

以竖屏中点为原点，屏幕向右为 X 正向，向上为 Y 正向，向观察者为 Z 正向。屏幕半宽为一单位，输入的有效宽度默认 65 mm，可校准至 45–90 mm。取 ARFaceAnchor 双眼局部位移均值，乘面部和竖屏视图矩阵，使用前摄朝向约定转换到屏幕坐标。镜头默认距顶部 10 mm，是待真机校准的近似值。校准中心以当前眼位消除横纵常量偏差。

给定眼位 E、屏幕宽高 W,H 和标准化设备坐标 x,y，视线为 E + t ((x,y H/W,0) − E)。所有眼位都在 t=1 通过同一玻璃点，t>1 时近远层相对移动。这是非对称透视的逆向射线形式，提供单视点运动视差。双眼看到同一图像，不输出双目立体对。

滤波器按时间戳计算指数权重 1 − exp(−Δt/τ)。变化快时缩小 τ，抑制滞后。丢失观测后保留 180 ms，再向惯性或居中估计回退，重获后有 160 ms 的平滑期。异常输入和奇异矩阵会在生成射线前过滤。倾斜仅是替代观察方式，无法测量眼睛位置。

### OUTWARD

将触点换算成 NDC，逆投影并用竖屏相机姿态旋转，向已有的平面几何发射 ARRaycastQuery。命中法线翻向观察者，墙面以重力确定向上，水平面以放置时横轴确定朝向。入口基底保存为 ARAnchor，每帧按标识取更新后的变换。ABYSS 只接受相机下方至少 25 cm 的水平面，无法区分所有桌面与地板。

设 V 为竖屏视图矩阵，A 为锚点矩阵。由 (VA)⁻¹ 取得局部相机。反投影中心、右侧与上侧三条射线，在相机坐标中将 Z 固定为 −1，再旋转到入口坐标，用差分向量重建每个像素的方向。与 z=0 相交得 t=−E.z/d.z。入口半径 0.52 m，局部参数乘半径可直接和相机光轴深度比较。深度图显示前景更近 45 mm 以上时保留相机像素。无深度时无法遮挡现实前景。深度与相机采样共用 displayTransform 逆变换，亮度与色度分平面取样。

圆形或裂隙距离函数控制内部遮罩、辉光、折射和色差。射线从交点继续进入同一虚拟世界。背面和未命中区域显示相机。现实扭曲只改变入口邻域的相机采样。每次只保留一个入口，不支持跨会话持久化或走进入口后切换整个空间。

## 材质、声音与性能

- INFINITY 用展开再折叠的反射射线和多层切角门框生成铜色长廊。球体用解析求交、菲涅耳近似和移动高光。指数雾模拟介质散射。
- COSMOS 对行星、卫星和环面按命中深度排序。程序噪声生成表面条纹、星云和粒子，定向光阴影由二次求交得到。
- ABYSS 在不同深度采样环形剖面，叠加角向结构、发光边缘与漂浮颗粒。三个世界使用近似电影色调映射输出 SDR，未实现完整物理路径追踪或 HDR 显示输出。
- AVAudioEngine 混合两路 48 kHz 单声道 24 秒循环，每路含九组整周期调制分音。切换时交叉淡化，AVAudioEnvironmentNode 根据相机局部坐标定位，Core Haptics 与入口过渡同步。
- 最多两帧在途，GPU 完成前保留 CVMetalTexture。目标 60 Hz，每 45 帧参考平均间隔与热状态调整 400–1080 像素绘制宽度。诊断值是帧提交间隔，不能证明 GPU 执行时间或 60 FPS 稳定性。内存警告会释放 drawable 和纹理缓存。进入后台停止追踪和音频，恢复时重新建立会话。

## 测试界限

传感器入口由 SensorSources 注入。模拟器参数 -fixture 固定眼位和时间，-denied 注入拒绝状态，-silent 禁止自动播放。正式设备由 AVFoundation 权限和 ARKit 能力决定路径。测试拒绝状态不等于弹出并拒绝真实系统授权。Inspect.swift 只检查画面中部亮度、对比度、重复误差及场景差别，不能判断所有闪烁与审美问题。

参考 [ARFaceAnchor](https://developer.apple.com/documentation/arkit/arfaceanchor)、[ARCamera](https://developer.apple.com/documentation/arkit/arcamera)、[ARFrame](https://developer.apple.com/documentation/arkit/arframe)、[MetalKit](https://developer.apple.com/documentation/metalkit) 和 [GitHub 标准 Runner 规格](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)。
