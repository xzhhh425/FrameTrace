# 帧探 · FrameTrace

**两条视频时长一样，帧数一样，画面也对得上吗？**

把原片和交付版放在一起，帧探会逐帧核验，带你直达疑似错位、停顿和声音变化的位置。也可以用一条成片核对整组切片。所有素材都在本机处理，打开内置示例就能试。

[**打开网页版**](https://xzhhh425.github.io/FrameTrace/)　·　[下载安装包](https://github.com/xzhhh425/FrameTrace/releases/latest)　·　[多端验收记录](Docs/多端验收.md)

![帧探正在复核原创示例《越岭》](Docs/主窗口.png)

## 安装

| 设备 | 入口 | 使用方法 |
| --- | --- | --- |
| macOS 14+ | [通用 ZIP](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/FrameTrace-1.1.1-macOS-universal.zip) | 原生 Mac 应用，支持 Apple 芯片和 Intel。解压后把「帧探.app」拖入「应用程序」。另附命令行和示例报告 |
| Windows | [x64 安装包](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/FrameTrace-1.1.1-Windows-x64.exe) · [ARM64 安装包](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/FrameTrace-1.1.1-Windows-arm64.exe) | 双击 EXE，为当前用户安装。可从开始菜单启动 |
| Debian / Ubuntu | [x64 DEB](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/FrameTrace-1.1.1-Linux-x64.deb) · [ARM64 DEB](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/FrameTrace-1.1.1-Linux-arm64.deb) | 在软件安装器中打开，或在下载目录执行 `sudo apt install ./FrameTrace-1.1.1-Linux-x64.deb`。ARM64 请换用对应文件名 |
| iPhone / iPad | [用 Safari 打开](https://xzhhh425.github.io/FrameTrace/) | 点分享，选「添加到主屏幕」。如有「作为 Web App 打开」选项，请开启 |
| Android 手机 / 平板 | [用 Chrome 打开](https://xzhhh425.github.io/FrameTrace/) | 点顶部「安装」或浏览器菜单里的「安装应用」或「添加到主屏幕」 |
| 其他桌面系统 | [安装网页应用](https://xzhhh425.github.io/FrameTrace/) | 在支持 WebCodecs 的新版 Chrome 或 Edge 中打开，也可直接使用网页版 |

<a href="https://xzhhh425.github.io/FrameTrace/"><img src="Docs/安装.png" width="128" alt="扫码打开帧探"></a>

扫码在手机或平板上打开。安装网页应用后，首次从图标启动时请保持联网，点顶部的盾牌确认「离线就绪」。应用和示例合计约 10 MB。离线时仍能选择新视频、核验、标记并导出。清除站点数据或设备回收缓存后需要重新联网加载。

**从 1.1.0 升级网页应用**　如果 Android 上出现 RGBX 提示，请联网打开一次，等新版本缓存完成，关闭所有帧探页面和独立应用，稍等几秒再打开。在帮助中确认版本为 1.1.1。

桌面安装包自带应用与示例，运行时无需联网或安装 FFmpeg。Linux 可能需要先由包管理器安装系统依赖。Mac 版采用本地签名，未经过 Apple 公证。Windows 版未进行代码签名。系统可能显示来源提示，请从本仓库的 [发布页](https://github.com/xzhhh425/FrameTrace/releases/tag/v1.1.1) 下载并核对 [SHA-256 清单](https://github.com/xzhhh425/FrameTrace/releases/download/v1.1.1/SHA256SUMS)。

<details>
<summary>查看手机、平板和桌面客户端</summary>

<img src="Docs/手机.png" alt="手机竖屏复核" width="31%"> <img src="Docs/平板.png" alt="平板竖屏复核" width="49%">

![桌面客户端](Docs/桌面.png)

</details>

## 先试 10 秒

打开应用。首次启动会加载原创示例《越岭》，两条视频都是 12 秒、288 帧。

1. 按 **3** 看差值图。缆车的轮廓会出现重影。
2. 按 **T**。帧探把 A 从第 137 帧移到第 143 帧，B 仍是第 137 帧。重影大幅消退，底部显示对齐前后的亮度 SSIM。原始数据保持同序。
3. 按 **1**，再按 **P**。只播放三处提示前后的片段，最后自动停下。示例里，B 提前了 6 帧，随后有 7 帧近似静止，音轨提前 320 毫秒结束。

手机或平板上，依次点击半黑半白的差值图标、「试对齐」和「恢复同序」，再从「发现」选择要看的位置。要再次打开示例，选「新建」→「打开示例」。原生 Mac 版从片名菜单选择「越岭 · 内置示例」。所有结果均由程序重新解码计算。

## 用自己的文件

点击「新建比对」。A 选择原片，B 选择交付片或多选切片。支持目录选择的设备也可以直接打开切片目录或整组交付目录。确认文件名与顺序，点「开始核验」。点击时间可以跳到帧号，点击书签可以记录复核意见。

桌面和网页客户端都支持拖入文件。网页应用通过系统文件选择器读取文件，浏览器和系统的解码支持会影响可用格式，建议先试 H.264 / AAC 的 MP4。若设备不能解码某条音轨，报告会标明检查范围。请用设备上的原始文件，以免相册导出或格式转换影响对照。

### 原生 Mac 版的额外入口

- 按 **⌘O**，或从 Finder 拖入两个视频。A 放原片、旧版或可信的成片，B 放需要核验的交付版。可以在开始前交换顺序。
- **⌘V** 支持 Finder 复制的文件和每行一个的本地绝对路径。程序只在你按下粘贴或点击读取按钮时访问剪贴板。
- 核对切片时，A 放成片，B 放直接包含切片的文件夹。按文件名中的数字排序，`2.mp4` 排在 `10.mp4` 前。隐藏文件和子目录不参与。请留意目录里是否混入其他视频。
- 可直接拖入 `merged.mp4` 或包含一组交付的目录。若存在多个可匹配的尝试，直接选择其中一个成片，确认识别出的同名切片目录。

支持下列两种常用目录结构。

```text
交付目录/                                video_concat/
├── merged.mp4                           ├── merged/
└── segments/                            │   └── change03-20261222-183045/
    ├── 0001.mp4                         │       └── merged.mp4
    └── 0002.mp4                         └── segments/
                                             └── change03-20261222-183045/
                                                 ├── 0001.mp4
                                                 └── 0002.mp4
```

### 少看片，优先看接缝

| 目标 | 操作 |
|---|---|
| 连看异常 | 在「发现」里按 **P**，每处从定位点前约 0.7 秒看到后约 0.95 秒 |
| 只看切点 | 在「切片」里按 **P**。按播放顺序复看每个相邻切片的接缝 |
| 提交复核意见 | **M** 加标记或编辑，切换到「标记」按 **P** 连看。**⇧⌘C** 复制中文结论 |
| 查固定水印、持续性改动 | **4** 查看全片累积差异。亮区代表同一位置持续或频繁变化，不能直接推算水印透明度 |
| 检查压缩变化 | **W** 跳到同序亮度 SSIM 最低帧，**3** 看绝对差，双击放大后拖动画面 |
| 排除时间错位 | 在疑似错位区按 **T** 试对齐，核对画面与指标变化。再次按 **T** 恢复 |
| 当场复验 | 原生 Mac 版用 **⌘R** 重新读取磁盘。其他客户端请重新选择文件 |

### 使用键盘时的快捷键

| 按键 | 动作 | 按键 | 动作 |
|---|---|---|---|
| 空格 | 播放 / 暂停 | **← / →** | 前后逐帧，按住 Shift 每次 10 帧 |
| **↑ / ↓** | 上一处 / 下一处发现 | **G** | 跳到帧号或时间，如 `00:05.667` |
| **1 / 2** | 划屏 / 并排 | **3 / 4** | 当前差值 / 全片累积 |
| 按住 **A** 或 **B** | 临时单看一侧 | **R** | 循环复看选中区间 |
| **F** | 专注预览 | **?** | 快捷键与计算方式 |
| **⌘E** | 导出 | **Esc** | 关闭弹层或停止当前任务 |

右下角的扬声器可选 A 或 B 试听，默认静音。大画幅或高速预览可能为保持播放速度而跳过显示帧。逐帧核验覆盖实际解码得到的全部帧。精确复查请暂停后用左右方向键。

## 报告与隐私

原生 Mac 版选择父目录，帧探新建独立文件夹，不覆盖已有目录。其他客户端点击「导出报告」→「生成报告」→「保存 ZIP」。解压后直接打开「报告.html」，接收人无需安装帧探。

| 文件 | 内容 |
|---|---|
| `报告.html` | 可独立离线打开，拖动划屏、点击提示、查看标记和媒体清单。带图时最多 24 组压缩预览，优先保留首项和标记。支持累积差异图与疑似错位位置的试对齐 |
| `结论.md` | 适合交给同事或粘进排查会话的中文说明 |
| `frames.csv` | 从 1 开始的帧序、原始与累计显示时间、切片序号与片内帧号、SSIM、PSNR、亮度与色度误差、相同像素标志、疑似偏移和运动量 |
| `manifest.json` | 文件名、大小、SHA-256、轨道、采样、音频包载荷摘要、发现和人工标记 |
| `SHA256SUMS` | 上述四份文件的校验清单。可在报告目录执行 `shasum -a 256 -c SHA256SUMS` |

程序只读所选媒体，不上传、不启动服务，也不读取 Worker 配置。导出不记录完整源路径。**分享前可关掉嵌入画面**，此时仍包含文件名、内容摘要和手写备注。网页、Windows 和 Linux 版仅在本次比对中保留标记，切换文件或关闭前请导出。原生 Mac 版将近期 12 组文件的本地路径、校验标识和标记保存在本机偏好设置中。重开时重新核验，按文件内容匹配标记。可在片名菜单里清除记录。示例不进历史。

## 核验口径

- 支持本机相应解码器可读取的 MP4、M4V、MOV，优先使用每类首条启用轨，没有启用轨时取首轨。原生 Mac 版对含完整参数集的部分 `hev1` 文件提供只读兼容视图。原文件及其摘要不变。未检测的其他轨道、字幕、附件和 DRM 文件不在结论范围内。
- 按显示顺序对照，首个有效视频帧从零秒起算。切片按各自视频显示时长累加，保留每片相对源文件的时间戳。跳过容器空编辑区间产生的填充图。帧数不同保留未匹配的尾部，不复制短片尾帧。
- 同解码尺寸下按解码方向比较 8 位 YUV 4:2:0 的可见像素。Mac 原生版使用视频范围，网页、Windows、Linux 版直接读取 I420 和 NV12，I420P10 降至 8 位比较。部分设备（如 Android Chromium）会先通过画布输出 RGBX、BGRX、RGBA 或 BGRA。此时按 BT.709 视频范围换算亮度，色度取每组 2×2 可见像素的平均值，忽略透明度。报告保留解码器输出的像素格式，跨设备的像素分数可能略有不同。亮度 SSIM 使用不重叠的 8×8 块，边缘按实际像素数加权。PSNR 使用 255 峰值。同序指标不随预览校正改变。**不能据此判断 10 位/HDR 源是否无损**。文件级相同另看 SHA-256。
- 错位推断通过 24×16 亮度缩略图搜索前后 12 帧。偏移量为正说明 B 更接近 A 后面的帧。CSV 中的 0 表示没有确认非零偏移。静态片段、快速变速、重构剪辑或更大错位可能无法可靠定位。暂停画面和转场也可能是有意安排。
- 亮度 SSIM 低于 0.88、亮度平均绝对差大于 10 或色度平均绝对差大于 7，会触发画面变化提示。相邻提示合并，已归入错位或停顿的帧不重复计算。差值预览对 RGB 绝对差放大 6 倍。累积图按 8×8 块平均亮度绝对差着色，每组独立归一。
- 音频包摘要按系统解复用后的载荷顺序拼接计算，不包括时间戳。所有切片都有音轨才给出整组的 `audioPacketCount` 和 `audioPacketPayloadSha256`。包数与载荷相同，仍可能有剪辑、播放时序或解码采样差异。JSON 中 `declaredEndPts` 为轨道声明的终点，`endPts` 为本机解码采样的终点。
- 音轨起止差、声明结束与解码结束相差约 45 毫秒以上时提示。包数或载荷不同时，以 10 毫秒为一格的音量包络估计前后 500 毫秒内的偏移，并检查至少 200 毫秒的新增静音。音频内容的推测供复听定位，无法直接证明口型同步。缺少足够变化、时长过短或重复节奏等情况可能无法判断。
- 结论只覆盖本机文件。发布、远端存储、ACK、生产表现仍需各自的证据。无提示只代表未命中当前规则。

## Mac 命令行

解压包或源码目录下均可使用同一个程序。默认只输出结论，给 `--out` 指定一个尚不存在的新目录才会写报告。

```bash
./frametrace --demo
./frametrace 原片.mp4 交付版.mp4 --out 本次核验
./frametrace merged.mp4 segments --json --no-images --out 本次切片核验
./frametrace video_concat --json --fail-on-findings
```

运行成功返回 0，输入或运行异常返回 1。启用 `--fail-on-findings` 后有待复核项返回 2，适合给现有脚本增加人工复核提醒。JSON 的 `inferred` 区分推断和直接检测。返回 0 不等于生产验收通过。

## 从源码构建

### 原生 macOS 应用和命令行

源码构建使用 macOS Command Line Tools、Swift 和 Clang。测试和重制示例会用到 FFmpeg，命令行与长片测试还使用 Python 3。以下命令从源码根目录按顺序执行。窗口测试需要已登录的 macOS 图形会话。

```bash
Tools/build.sh
open dist/帧探.app
Tests/core.sh
Tools/build.sh ui
Tests/cli.sh
Tests/report.sh
Tests/coverage.sh
Tests/long-run.sh
Tests/long-run.sh --hd
Tools/package.sh 新发布包.zip
```

`Sources/Analysis` 包含 AVFoundation 读取、像素比对、时间与音频分析，`Sources/Views` 和 `Sources/App` 实现原生界面，`Sources/Export` 供桌面和命令行共同使用。示例《越岭》由 `Tools/Ridge.cpp` 程序绘制，使用 `Tools/make-example.sh` 生成两份视频和噪声模拟的环境声。

### 网页、Windows 和 Linux

使用 Node.js 22.16+、npm、curl 和 unzip。以下命令从项目根目录执行。浏览器端到端测试会在本机启动一个临时服务器，生成受控测试素材需要 FFmpeg。

```bash
Tests/fixtures.sh
cd Client
npm ci
npx playwright install chromium webkit
npm test
npm run preview
```

预览地址为 [本机 FrameTrace](http://127.0.0.1:49326/FrameTrace/)。只构建静态站点可运行 `npm run build`。将 `dist/web` 内的文件完整放到同一 HTTPS 目录即可部署，支持子目录。离线缓存只包含应用自己的资源，不包含用户选择的文件。不要在文件管理器中直接双击网页入口。

打包使用 Docker 的 Linux 工具链。停止预览后，在 `Client` 目录执行下列命令。

```bash
docker build -t frametrace-local-toolkit:1 -f tools/Dockerfile tools
npm run build
npm run desktop
```

可用 `npm run desktop -- linux-x64` 单独构建一个目标，可选 `web`、`linux-x64`、`linux-arm64`、`win32-x64`、`win32-arm64`。安装包写入项目根目录的 `dist/packages`。构建脚本从 Electron 官方发行页下载固定版本，并校验 `Client/desktop/runtime.sha256`，打包容器不联网。

原生与跨端共享 `Sources/Analysis/PixelCore.h` 中的像素统计和亮度缩略图算法。跨端版由 Web Worker 读取媒体，使用 WebCodecs 解码，WebAssembly 比对可见像素。像素内核有随源码提供的编译产物，修改 C 代码时用支持 wasm32 的 Clang 和 wasm-ld 执行 `Client/tools/kernel.sh`，再重新构建。网页及桌面包都带有依赖许可清单。
