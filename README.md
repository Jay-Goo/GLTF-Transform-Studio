# GLTF Transform Studio (macOS Universal)

原生 macOS 应用，支持 **Apple Silicon (`arm64`)** 与 **Intel (`x86_64`)** 通用二进制（Universal Binary），用于可视化运行 `gltf-transform` 压缩、参数调整与离线 3D 实时对比预览。

## 主要功能

- **启动自动检测与安装 `gltf-transform`**
  - 每次启动自动扫描本机及常见 Node 管理路径（Homebrew、nvm、fnm、volta、asdf、mise 及应用内置目录）。
  - 未安装时自动安装（必要时按当前芯片架构自动下载 Node.js LTS 并安装 `@gltf-transform/cli` 至应用独立目录，无需 `sudo`），全程展示百分比进度条与实时日志。
- **一键压缩（支持自定义全部参数）**
  - 默认执行：`gltf-transform optimize input.glb output.glb --compress draco --texture-compress webp --texture-size 1024`。
  - 支持多文件拖放批量队列、快捷预设、输出目录/后缀/安全覆盖设置，以及 `optimize` 全量高级参数调节。
- **内置离线 3D 实时预览与无重载对比**
  - 右侧全高 3D 预览区（基于 `WKWebView` + 离线 Three.js `GLTFLoader` / `DRACOLoader` / `MeshoptDecoder` / `KTX2Loader`），支持鼠标交互、线框/网格/旋转/动画播放控制及独立预览窗口（`⌘P`）。
  - 压缩前后双模型内存缓存，切换「压缩后 / 原始模型」完整保留相机视角、缩放与渲染状态，无需重新加载。

## 构建通用应用

环境要求：macOS 13.0+，已安装 Xcode Command Line Tools。

```bash
chmod +x build.sh
./build.sh
```

构建产物将生成于 `build/` 目录：
- `build/GLTF Transform Studio.app`（`x86_64` + `arm64` 通用二进制）
- `build/GLTF-Transform-Studio-macOS-Universal.zip`
