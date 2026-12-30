# GLTF Transform Studio

原生 macOS 桌面应用（**Apple Silicon `arm64` + Intel `x86_64` Universal Binary**），用于可视化运行 [`gltf-transform`](https://gltf-transform.dev/) 进行模型压缩、参数自定义调节，以及离线 3D 实时预览与压缩前后对比。

## 下载安装

前往 [Releases v1.0.0](https://github.com/Jay-Goo/GLTF-Transform-Studio/releases/tag/v1.0.0) 下载最新安装包（`GLTF-Transform-Studio-macOS-Universal.zip`），或直接取仓库中的 [`releases/GLTF-Transform-Studio-macOS-Universal.zip`](releases/GLTF-Transform-Studio-macOS-Universal.zip)。

解压后将 `GLTF Transform Studio.app` 拖入「应用程序」即可使用（支持 macOS 13.0+，兼容 Apple Silicon 与 Intel 芯片）。

> **首次打开提示**：由于当前分发包使用本地自签名（Ad-hoc Sign），如首次运行被系统安全策略拦截，可在「系统设置 → 隐私与安全性」中点击「仍要打开」，或在访达中右键点击应用选择「打开」。

---

## 核心特性

### 1. 启动自动检测与自动安装 `gltf-transform`
- 每次启动自动扫描本机环境与常见 Node.js 安装路径（应用内置目录、`/opt/homebrew/bin`、`/usr/local/bin`、`nvm`、`fnm`、`volta`、`asdf`、`mise` 等）。
- 若未检测到可用的 `gltf-transform`，应用会自动开始安装流程并实时显示百分比进度条与安装日志：
  - 若缺少 `Node.js >= 20` / `npm`，自动按当前 Mac 架构（`darwin-arm64` / `darwin-x64`）下载官方 Node.js LTS 并解压至 `~/Library/Application Support/GLTFTransformStudio/node`（或回退到 `brew install node`）。
  - 自动执行 `npm install -g --prefix ~/Library/Application Support/GLTFTransformStudio/npm-global @gltf-transform/cli`，全程无需 `sudo` 权限。
- 顶部「环境管理」可查看当前 CLI / Node 路径、重新检测、更新内置环境或指定自定义二进制路径。

### 2. 一键压缩与可调参数
- 默认一键压缩命令：
  ```bash
  gltf-transform optimize input.glb output.glb --compress draco --texture-compress webp --texture-size 1024
  ```
- 支持拖入或选取单个/多个 `.glb` / `.gltf` 模型进行批量队列压缩，实时显示命令预览（可一键复制）、执行日志、压缩前后文件体积与节省百分比。
- 点击顶部 **「压缩参数」** 按钮可展开右侧参数设置面板（默认收起），支持：
  - 4 套快捷预设（默认 Draco+WebP+1024、极限体积压缩、高画质展示、GPU/游戏引擎 KTX2）及一键恢复默认
  - 核心参数：`--compress`（`draco` / `meshopt` / `quantize` / `false`）、`--meshopt-level`、`--texture-compress`（`webp` / `ktx2` / `avif` / `auto` / `false`）、`--texture-size`
  - 全部 `optimize` 高级参数（`--simplify*`、`--flatten`、`--join*`、`--instance*`、`--palette*`、`--prune*`、`--weld`、`--resample`、`--sparse`、`--vertex-layout`、`--verbose` 及自定义附加参数）
  - 输出方式：同目录加后缀（默认 `_optimized`）、指定输出目录或安全覆盖原文件（先写临时文件再原子替换）

### 3. 内置离线 3D 预览与无重载对比
- 右侧全高 3D 预览区基于 `WKWebView` + 离线 Three.js（`GLTFLoader` + `DRACOLoader` + `MeshoptDecoder` + `KTX2Loader` + `RoomEnvironment`），无需联网即可预览 Draco / Meshopt / WebP / KTX2 模型及带外部 `.bin` 与贴图的 `.gltf`。
- 默认采用 **正脸平视居中构图**，支持鼠标左键旋转、右键平移、滚轮缩放，以及 **重置视角 / 线框 / 网格 / 自动旋转 / 深浅背景 / 动画播放暂停**，并显示面数、网格数、材质与纹理统计。
- 支持 **「独立窗口」**（快捷键 `⌘P`）同步预览。
- **压缩前后无重载对比**：在 **「压缩后」/「原始模型」** 间切换时直接切换内存缓存的已加载场景，完整保留当前相机视角、缩放、线框、网格、背景与动画播放进度。

---

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘O` | 打开 `.glb` / `.gltf` 模型文件 |
| `⌘R` | 开始一键压缩 |
| `⌘P` | 打开独立 3D 预览窗口 |
| `⌥⌘S` | 展开 / 收起压缩参数面板 |
| `⇧⌘E` | 重新检测 `gltf-transform` 环境 |

---

## 从源码构建（Universal Binary）

系统要求：macOS 13.0+，已安装 Xcode Command Line Tools。

```bash
git clone https://github.com/Jay-Goo/GLTF-Transform-Studio.git
cd GLTF-Transform-Studio
chmod +x build.sh
./build.sh
```

脚本将分别编译 `arm64` 与 `x86_64` 切片并通过 `lipo` 合并为通用二进制，输出至：
- `build/GLTF Transform Studio.app`
- `build/GLTF-Transform-Studio-macOS-Universal.zip`
