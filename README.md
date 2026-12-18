# PhotoApple

面向 iPhone 的专业级拍照、录像、相册与修图应用：iOS 26 原生（Swift 6 + SwiftUI），采用 Liquid Glass 设计语言，所有照片与编辑数据只在设备端处理。

> 当前阶段：**V1 功能完整版**（专业相机 + 图库 + 修图 + 设置）。应用名称 `PhotoApple`、Bundle ID `com.mynameiswangdi.photoapple` 均为占位，上架前可改。

## 功能一览

### 相机（AVFoundation）

- 多摄虚拟设备：三摄 / 双广角自动识别，变焦预设覆盖 0.5× 超广角、1× 主摄与长焦（2× / 3× / 5× 等，按设备能力动态生成）；前后镜头切换。
- 拍摄模式：照片、视频（含录音、录制计时、停止）、专业。
- ProRAW：支持机型（A17 Pro 及以上后置）自动显示 RAW 按钮，可拍摄 DNG；设置中可设为默认开启。
- 专业模式：实时 ISO / 快门 / EV / 白平衡读数；手动曝光（ISO、快门 13 档 1/8000s–1/2s）、手动白平衡（2500–9000K）、手动对焦（滑轨）；一键恢复 AUTO / AF；自动模式下滑块调节曝光补偿 EV（-2…+2）。
- 辅助：三分构图网格、重力感应水平仪（倾斜校正，接近水平时高亮提示）；设置中开关。

### 图库（PhotoKit）

- 权限管理：自动申请读写真权限，支持「有限访问」横幅与系统管理面板入口，拒绝后提供跳转系统设置。
- 网格浏览：全部 / 照片 / 视频 / 收藏 四个分类筛选；视频显示时长角标，收藏显示心形角标；下拉刷新与回到前台自动刷新。
- 视频播放：AVKit 播放，显示时长与分辨率，支持收藏切换。
- 点开照片直接进入修图。

### 修图（Core Image）

- 9 项可调参数：曝光、对比度、饱和度、自然饱和度、色温、高光、阴影、锐化、暗角，实时预览。
- 7 个内置预设：原片、通透、胶片、黑白、冷调、暖阳、浓郁；预设后仍可继续微调，滑动即脱离预设状态。
- 撤销 / 重做（上限 60 步，一次连续拖动只记一步）；重置当前参数 / 重置全部。
- 按住画面对比原图；收藏；「保存副本」按全尺寸重新渲染后写入系统相册，原图保持不变；保存后图库自动刷新。

### 设计

- Liquid Glass 全面覆盖：`glassEffect`、`GlassEffectContainer` + `glassEffectID` 的选中胶囊变形过渡、`.buttonStyle(.glass / .glassProminent)`、`scrollEdgeEffectStyle(.soft, for: .top)`、系统悬浮 Tab 栏。

### 并发

- Swift 6 语言模式 + 默认 MainActor 隔离 + 严格并发检查；相机引擎为独立串行队列的 `nonisolated` 类，通过 `Sendable` 事件回调主线程。

## 目录结构

```
PhotoApple/
  App/           入口与根 TabView
  Camera/        CameraEngine（AVCaptureSession 封装）/ CameraModel / CameraView / 预览层
  Library/       PhotoLibraryModel（PhotoKit）/ LibraryView / 缩略图 / VideoPlayerView
  Editor/        EditRecipe（调整栈 + Core Image）/ EditPreset / PhotoEditorModel / PhotoEditorView
  Settings/      设置与关于
  Shared/        GlassIconButton、LevelModel（水平仪）、AppSettings、ImageHelpers
  Resources/     Assets.xcassets（占位图标与强调色）
PhotoAppleTests/ 单元测试（Swift Testing）：EditRecipe / EditPreset / 相机参数与读数
project.yml      XcodeGen 工程描述（唯一真源）
.github/workflows/ios.yml  GitHub Actions：模拟器测试 + 真机 SDK 无签名编译
```

## 在 GitHub 上编译（当前方式）

推送到 `main` 或手动触发 **Actions → iOS CI** 即可，工作流会：

1. 在 `macos-26`（Xcode 26.6 / iOS 26.5 SDK）上安装 XcodeGen 并生成 `PhotoApple.xcodeproj`；
2. 用 iPhone 17 Pro (iOS 26.5) 模拟器执行 `xcodebuild test`（含单元测试）；
3. 用 `generic/platform=iOS` 做一次无签名的真机 SDK 编译；
4. 上传测试结果 `TestResults.xcresult` 作为 Artifact。

> 提示：私有仓库的 macOS Runner 按 10 倍抵扣免费额度（免费版约 200 分钟/月）；公开仓库的标准 Runner 免费。可在仓库 Settings 里切换可见性。

## 在租用的 Mac 上打包上架

```bash
brew install xcodegen
xcodegen generate
open PhotoApple.xcodeproj
```

1. 在 Xcode → Target `PhotoApple` → Signing & Capabilities 选择你的 Team，必要时修改 Bundle ID；
2. 连接 iPhone 真机运行（相机、ProRAW、录像只在真机可用）；
3. `Product → Archive` → Distribute App → App Store Connect / TestFlight。

上架前需补齐：正式应用名与图标、隐私政策 URL、App Privacy 问卷（相机/麦克风/相册等数据说明）、订阅内购（如做商业化）、App Store 截图与描述。App Store 自 2026-04-28 起要求 Xcode 26+ 与 iOS 26 SDK 构建，本项目满足。

## 路线图

- **M1 相机 ✅**：多摄虚拟设备与 0.5×/长焦切换、手动 ISO/快门/白平衡/对焦、水平仪与网格、ProRAW；高分辨率（48MP/24MP）与 Log/ProRes 后续追加
- **M2 修图 ✅（基础）**：9 参数 + 预设 + 撤销重做 + 对比原图 + 保存副本；曲线、HSL、局部调整、LUT、编辑数据写回系统相册（`PHContentEditingOutput`）后续追加
- **M3 视频**：AVFoundation 剪辑、调色、变速、导出
- **M4 AI**：Vision 主体分割/消除、超分降噪（Core AI）、自然语言搜图（Foundation Models）、App Intents / 聚焦
- **M5 上架**：订阅、TestFlight、审核素材

## 已知限制

- 编辑结果保存为「副本」，尚未把调整参数写回系统相册的编辑数据；
- 视频仅支持播放与收藏，剪辑在 M3；
- 相机参数（网格/水平仪/ProRAW）在「设置」Tab 中修改；
- 应用图标为占位图。