# GLTF Transform Studio

macOS 原生桌面应用（Apple Silicon + Intel 通用），用图形界面运行 [`gltf-transform`](https://gltf-transform.dev/) 压缩 GLB / glTF 模型，并内置离线 3D 预览，可对比压缩前后效果。

![GLTF Transform Studio 截图](docs/screenshot.png)

## 环境要求

| 项目 | 要求 |
| --- | --- |
| 系统 | macOS 13.0+（Apple Silicon / Intel） |
| Node.js | >= 20（可由应用自动安装） |
| gltf-transform CLI | `@gltf-transform/cli`（可由应用自动安装） |
| 联网 | 仅首次自动安装环境时需要；预览与压缩可离线使用 |

## 安装

1. 前往 [Releases](https://github.com/Jay-Goo/GLTF-Transform-Studio/releases) 下载 `GLTF-Transform-Studio-macOS-Universal.zip`（也可使用仓库内 [`releases/`](releases/GLTF-Transform-Studio-macOS-Universal.zip)）。
2. 解压后将 `GLTF Transform Studio.app` 拖入「应用程序」。
3. 首次打开若被系统拦截（应用为 Ad-hoc 自签名）：「系统设置 → 隐私与安全性」点击「仍要打开」，或在访达中右键应用选择「打开」。

## 环境配置

应用每次启动会自动检测 `gltf-transform` 与 Node.js，通常无需手动配置。

- **自动检测路径**：应用内置目录、`/opt/homebrew/bin`、`/usr/local/bin`、`nvm`、`fnm`、`volta`、`asdf`、`mise` 等。
- **自动安装**：未检测到时自动安装，并显示进度与日志，全程无需 `sudo`：
  - 缺少 Node.js >= 20 时，下载对应架构的官方 Node.js LTS 到 `~/Library/Application Support/GLTFTransformStudio/node`（失败则回退 `brew install node`）。
  - 执行 `npm install -g --prefix ~/Library/Application Support/GLTFTransformStudio/npm-global @gltf-transform/cli`。
- **手动管理**：点击顶部「环境管理」，可查看 CLI / Node 路径、重新检测（`⇧⌘E`）、更新内置环境或指定自定义二进制路径。
- **自行安装（可选）**：
  ```bash
  npm install -g @gltf-transform/cli
  ```

顶部状态栏显示「gltf-transform vX.Y.Z 已就绪」即表示环境可用。

## 使用方法

1. **导入模型**：将 `.glb` / `.gltf` 拖入窗口，或点击「选择文件」（`⌘O`），支持多文件批量。
2. **（可选）调整参数**：点击「压缩参数」（`⌥⌘S`）展开面板：
   - 4 套预设：默认 Draco+WebP+1024、极限体积、高画质展示、GPU/游戏引擎 KTX2
   - 核心参数：`--compress`（`draco` / `meshopt` / `quantize` / `false`）、`--texture-compress`（`webp` / `ktx2` / `avif` / `auto` / `false`）、`--texture-size`、`--meshopt-level`
   - 全部 `optimize` 高级参数及自定义附加参数
   - 输出方式：同目录加后缀（默认 `_optimized`）、指定输出目录、或安全覆盖原文件
3. **开始压缩**：点击「一键压缩」（`⌘R`）。默认命令：
   ```bash
   gltf-transform optimize input.glb output.glb --compress draco --texture-compress webp --texture-size 1024
   ```
   命令预览可一键复制；任务列表显示压缩前后体积与节省比例，下方为执行日志。
4. **预览与对比**：右侧 3D 预览支持左键旋转、右键平移、滚轮缩放，以及重置视角 / 线框 / 网格 / 自动旋转 / 背景切换 / 动画播放。在「压缩后」与「原始模型」间切换时保留当前视角，「独立窗口」（`⌘P`）可单独打开预览。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘O` | 打开模型文件 |
| `⌘R` | 开始压缩 |
| `⌘P` | 独立 3D 预览窗口 |
| `⌥⌘S` | 展开 / 收起压缩参数面板 |
| `⇧⌘E` | 重新检测环境 |

## 从源码构建

需要 macOS 13.0+ 与 Xcode Command Line Tools：

```bash
git clone https://github.com/Jay-Goo/GLTF-Transform-Studio.git
cd GLTF-Transform-Studio
chmod +x build.sh
./build.sh
```

脚本分别编译 arm64 与 x86_64 并用 `lipo` 合并，输出到 `build/GLTF Transform Studio.app` 和 `build/GLTF-Transform-Studio-macOS-Universal.zip`。
