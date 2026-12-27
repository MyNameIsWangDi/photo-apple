# PhotoApple

面向 iPhone 的专业级拍照、录像、相册与修图应用：iOS 26 原生（Swift 6 + SwiftUI），采用 Liquid Glass 设计语言，所有照片与编辑数据只在设备端处理。

> 当前阶段：**V2.2 专业色彩版**（LUT 管线 + 视频 LOG 还原与调色 + 内联相机/图库/修图工作台）。应用名称 `PhotoApple`、Bundle ID `com.mynameiswangdi.photoapple` 均为占位，上架前可改。

## 功能一览

### 相机（AVFoundation）

- 多摄虚拟设备：三摄 / 双广角自动识别，变焦预设覆盖 0.5× 超广角、1× 主摄与长焦（2× / 3× / 5× 等，按设备能力动态生成）；前后镜头切换。
- 拍摄模式：照片、视频（含录音、录制计时、停止）、专业；普通照片优先以 HEIF 保存，开启 RAW 时输出 DNG。
- ProRAW：支持机型（A17 Pro 及以上后置）自动显示 RAW 按钮，可拍摄 DNG；设置中可设为默认开启。
- 点按对焦 / 测光：单击取景框任意位置，AF/AE 切换到该点并显示对焦框，约 1.5 秒后自动恢复连续对焦曝光；手动模式下点按会自动退回自动。
- AE/AF 锁定：双击取景框即可在该点锁定对焦与曝光，对焦框显示锁标并常驻，顶部出现「AE/AF 已锁定」胶囊；再次单击、开启手动曝光/对焦或切换镜头即解除。
- 捏合变焦：取景框双指捏合连续变焦（0.5×–最大可用倍率）；点击变焦胶囊使用设备端平滑变焦过渡；视频与照片均启用防抖（若设备支持）。
- 定时拍摄：关闭 / 3 秒 / 10 秒，倒计时期间可再次点击快门取消。
- 专业模式：实时 ISO / 快门 / EV / 白平衡读数；手动曝光（ISO、快门 13 档 1/8000s–1/2s）、手动白平衡（2500–9000K）、手动对焦（滑轨）；一键恢复 AUTO / AF；自动模式下滑块调节曝光补偿 EV（-2…+2）。
- 辅助：三分构图网格、重力感应水平仪（倾斜校正，接近水平时高亮提示）；设置中开关。
- 触感反馈：快门、录像开始/停止、变焦与模式切换、倒计时逐秒、对焦、操作失败均有触感提示，可在设置中关闭。
- 抓拍显示：捏合变焦时顶部浮现当前倍率胶囊（如 `2.4×`）；拍照格式可在设置中切换优先 HEIF 或 JPEG。

### 图库（PhotoKit）

- 权限管理：自动申请读写真权限，支持「有限访问」横幅与系统管理面板入口，拒绝后提供跳转系统设置。
- 原生照片 App 风格浏览：顶部玻璃胶囊分段切换「年 / 月 / 全部照片」；「全部照片」按天分组时间线（今天 / 昨天 / 具体日期），「月」按 `M月` / `yyyy年M月` 分组，「年」按年份分组；粘性玻璃大标题显示分组数量。
- 无边缝网格与双指缩放：缩略图铺满屏幕宽度、1.5pt 细缝；双指捏合实时切换 3–6 列网格密度并持久化；视频显示时长角标，收藏显示心形角标。
- 筛选与刷新：右上角玻璃菜单切换全部 / 照片 / 视频 / 收藏，并可手动刷新；回到前台自动刷新。
- 快捷管理：长按缩略图可选择 / 查看信息 / 切换收藏 / 删除（删除前有二次确认），操作后列表即时刷新。
- 多选批量管理：工具栏「选择」进入多选模式，支持点选、长按快捷选择、全选 / 取消全选，选中角标位于缩略图右下角；底部毛玻璃操作栏一键批量收藏、取消收藏或删除（删除前确认）。
- 照片信息：读取系统相册资源与 EXIF，显示尺寸、文件大小、格式、相机与镜头、焦距（含 35mm 等效）、光圈、快门、ISO、曝光补偿、拍摄/修改时间、位置等；视频显示时长、画面尺寸、帧率与文件大小。
- 视频播放：AVKit 播放，显示时长与分辨率，支持收藏切换。
- 点开照片直接进入修图。

### 修图（Core Image）

- 11 项可调参数：曝光、对比度、饱和度、自然饱和度、色温、高光、阴影、清晰度、锐化、暗角、颗粒（胶片单色颗粒），实时预览；亮度直方图随调整实时更新。
- 7 个内置预设：原片、通透、胶片（含胶片颗粒与暗角）、黑白（含颗粒）、冷调、暖阳、浓郁；预设后仍可继续微调，滑动即脱离预设状态。
- 自动增强：按原图平均亮度自动计算曝光补偿并优化对比、鲜艳度、清晰度与阴影/高光；可撤销、可继续微调。
- 裁剪与旋转：原始 / 1:1 / 4:5 / 3:4 / 4:3 / 16:9 居中比例裁剪；顺时针 90° 旋转、水平镜像、一键还原；实时预览，可与调色叠加并一起撤销，风格预设不会清除裁剪与旋转。
- 工作流：拷贝 / 粘贴编辑参数（JSON 经系统剪贴板，可跨照片复用；粘贴后若与预设一致会自动高亮）。
- 撤销 / 重做（上限 60 步，一次连续拖动只记一步）；重置当前参数 / 重置全部。
- 按住画面对比原图；收藏；「保存副本」按全尺寸重新渲染后写入系统相册，原图保持不变；保存后图库自动刷新。

### 专业色彩：LUT 与 LOG（V2.2）

- **12 款内置电影 LUT**：青橙电影、柯达胶片、富士经典、漂白旁路、赛博霓虹、暖调港风、冰川冷调、银盐黑白、高反差黑白、日系柔雾、废土黄沙、落日熔金；33³ 立方体实时预览 + 强度混合（0–100%）。
- **`.cube` 导入 / 导出**：支持标准 Adobe `.cube`（3D/1D、DOMAIN_MIN/MAX、TITLE、注释；65 点自动重采样到 Core Image 上限 64 点，1D 自动展开为 3D）；可把当前照片调色（LOG 还原 + 基础调色 + 创意 LUT）导出为标准 33³ `.cube` 并通过系统分享保存。
- **6 种 LOG 还原**：Apple Log（BT.2020）、Sony S-Log3（S-Gamut3.Cine）、Panasonic V-Log（V-Gamut）、Canon C-Log3（Cinema Gamut）、DJI D-Log（D-Gamut）、Fujifilm F-Log2（F-Gamut）。按官方曲线解码 → 曝光补偿 / 白平衡 / 色调 → 色域矩阵转 Rec.709 → 高光软肩压缩 → Rec.709 OETF + 显示 S 曲线与轻微饱和度恢复；还原强度可调。
- **照片内联 LUT 面板**：修图工作台新增「LUT」一级模式，LOG 曲线芯片 + 曝光/白平衡/色调/强度滑杆 + LUT 缩略图 + 强度滑杆 + 导入/删除/导出，全部内联无弹窗。
- **视频 LOG 调色工作台**：图库点按视频先预览，预览页「编辑视频」进入；AVVideoComposition + CIFilter 逐帧实时预览，四个内联分区：
  - LOG：6 种 LOG 还原 + 曝光 / 白平衡 / 色调 / 强度；
  - LUT：12 款内置 + 导入 `.cube` + 强度混合 + 原片对比；
  - 调色：曝光、对比度、饱和度、色温、高光、阴影；
  - 裁剪：起点 / 终点、静音、重置；导出为 MP4 并保存到相册（原视频不修改）。
- **相机 Apple Log 录制**：视频模式内联 Apple Log 开关；支持机型（`activeFormat.supportedColorSpaces.contains(.appleLog)`，iPhone 15 Pro 及以上）切换设备色彩空间为 `.appleLog` 并以 HEVC 10-bit 写入；设置页可设默认开启；回到照片/专业模式自动恢复 sRGB。
- 全部 LUT 解析、LOG 曲线与视频逐帧调色均在本机完成。

### 设计

- Liquid Glass 全面覆盖：`glassEffect`、`GlassEffectContainer` + `glassEffectID` 的选中胶囊变形过渡、`.buttonStyle(.glass / .glassProminent)`、`scrollEdgeEffectStyle(.soft, for: .top)`、系统悬浮 Tab 栏。

### 并发

- Swift 6 语言模式 + 默认 MainActor 隔离 + 严格并发检查；相机引擎为独立串行队列的 `nonisolated` 类，通过 `Sendable` 事件回调主线程。

## 目录结构

```
PhotoApple/
  App/           入口与根 TabView
  Camera/        CameraEngine（AVCaptureSession 封装）/ CameraModel / CameraView / 预览层
  Library/       PhotoLibraryModel（PhotoKit）/ LibraryView / 缩略图 / VideoPlayerView / AssetInfoView（EXIF 与视频信息）
  Editor/        EditRecipe（调整栈 + Core Image）/ EditPreset / ImageStatistics（直方图与自动增强）/ PhotoEditorModel / PhotoEditorView
  Settings/      设置与关于
  Shared/        GlassIconButton、LevelModel（水平仪）、AppSettings、ImageHelpers、Haptics（触感反馈）
  Resources/     Assets.xcassets（占位图标与强调色）
PhotoAppleTests/ 单元测试（Swift Testing）：EditRecipe / EditPreset / 图像统计与自动增强 / 相机参数、定时与读数 / 图库分组
PhotoAppleUITests/ UI 测试：真实点击系统相册完全访问弹窗，供截图流程使用
project.yml      XcodeGen 工程描述（唯一真源）
.github/workflows/ios.yml  GitHub Actions：模拟器测试 + 真机 SDK 无签名编译 + 模拟器截图
```

## 在 GitHub 上编译（当前方式）

推送到 `main` 或手动触发 **Actions → iOS CI** 即可，工作流会：

1. 在 `macos-26`（Xcode 26.6 / iOS 26.5 SDK）上安装 XcodeGen 并生成 `PhotoApple.xcodeproj`；
2. 用 iPhone 17 Pro (iOS 26.5) 模拟器执行 `xcodebuild test`（含单元测试与 UI 测试）；
3. 用 `generic/platform=iOS` 做一次无签名的真机 SDK 编译；
4. 截取相机 / 图库 / 月视图 / 年视图 / 编辑器 / 裁剪 / 设置等页面并上传截图与测试结果 Artifact。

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
- **M2 修图 ✅（进阶）**：11 参数 + 7 预设 + 直方图 + 自动增强 + 拷贝/粘贴参数 + 撤销重做 + 对比原图 + 保存副本；曲线、HSL、局部调整、LUT、编辑数据写回系统相册（`PHContentEditingOutput`）后续追加
- **M3 视频**：AVFoundation 剪辑、调色、变速、导出
- **M4 AI**：Vision 主体分割/消除、超分降噪（Core AI）、自然语言搜图（Foundation Models）、App Intents / 聚焦
- **M5 上架**：订阅、TestFlight、审核素材

## 已知限制

- 编辑结果保存为「副本」，尚未把调整参数写回系统相册的编辑数据；
- 视频仅支持播放与收藏，剪辑在 M3；
- 相机参数（网格/水平仪/ProRAW）在「设置」Tab 中修改；
- 应用图标为占位图。