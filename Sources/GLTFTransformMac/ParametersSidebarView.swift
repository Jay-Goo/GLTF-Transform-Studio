import SwiftUI

struct ParametersSidebarView: View {
    @ObservedObject var runner: CompressionRunner
    var onCollapse: (() -> Void)? = nil
    @State private var showAdvanced = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                presetsSection
                Divider()
                coreOptionsSection
                Divider()
                outputSection
                Divider()
                advancedSection
            }
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    private var headerSection: some View {
        HStack {
            Label("压缩参数设置", systemImage: "slider.horizontal.3")
                .font(.headline)
            Spacer()
            Button("恢复默认") {
                runner.resetOptionsToDefault()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .disabled(runner.options == .defaultOneClick)

            if let onCollapse {
                Button(action: onCollapse) {
                    Image(systemName: "sidebar.right")
                }
                .buttonStyle(.borderless)
                .help("收起右侧参数设置")
            }
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("快捷预设")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(CompressionPreset.builtIn) { preset in
                    let isSelected = runner.options == preset.options
                    Button {
                        runner.applyPreset(preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text(preset.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .textBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.22), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var coreOptionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("核心参数 (optimize)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("几何压缩 (--compress)")
                    .font(.caption)
                Picker("", selection: $runner.options.compress) {
                    ForEach(GeometryCompression.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .labelsHidden()
            }

            if runner.options.compress == .meshopt {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Meshopt 级别 (--meshopt-level)")
                        .font(.caption)
                    Picker("", selection: $runner.options.meshoptLevel) {
                        ForEach(MeshoptLevel.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("纹理压缩 (--texture-compress)")
                    .font(.caption)
                Picker("", selection: $runner.options.textureCompress) {
                    ForEach(TextureCompression.allCases) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("最大纹理尺寸 (--texture-size)")
                        .font(.caption)
                    Spacer()
                    TextField("", value: $runner.options.textureSize, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.caption, design: .monospaced))
                    Text("px")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    ForEach(OptimizeOptions.textureSizePresets, id: \.self) { size in
                        Button("\(size)") {
                            runner.options.textureSize = size
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(runner.options.textureSize == size ? .accentColor : .secondary)
                    }
                }
            }
        }
    }

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("输出设置")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Picker("输出方式", selection: $runner.outputMode) {
                ForEach(OutputMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()

            if runner.outputMode == .customFolder {
                HStack {
                    Text(runner.customOutputFolder?.path ?? "未选择目录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("选择目录…") {
                        runner.pickCustomOutputFolder()
                    }
                    .controlSize(.small)
                }
            }

            if runner.outputMode != .overwriteSource {
                HStack {
                    Text("文件后缀")
                        .font(.caption)
                    Spacer()
                    TextField("_optimized", text: $runner.outputSuffix)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                        .font(.system(.caption, design: .monospaced))
                }
            } else {
                Text("警告：将直接覆盖原模型文件。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            Toggle("拖入文件后自动开始压缩", isOn: $runner.autoRunOnDrop)
                .font(.caption)
        }
    }

    private var advancedSection: some View {
        DisclosureGroup("高级参数 (optimize 选项)", isExpanded: $showAdvanced) {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    Toggle("网格简化 (--simplify)", isOn: $runner.options.simplify)
                    if runner.options.simplify {
                        HStack {
                            Text("简化误差 (--simplify-error)")
                            Spacer()
                            TextField("0.0001", value: $runner.options.simplifyError, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 85)
                                .multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Text("保留比例 (--simplify-ratio, 0=自动)")
                            Spacer()
                            TextField("0", value: $runner.options.simplifyRatio, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 85)
                                .multilineTextAlignment(.trailing)
                        }
                        Toggle("锁定拓扑边界 (--simplify-lock-border)", isOn: $runner.options.simplifyLockBorder)
                    }
                }

                Divider()

                Group {
                    Toggle("展平节点层级 (--flatten)", isOn: $runner.options.flatten)
                    Toggle("合并网格 (--join)", isOn: $runner.options.join)
                    if runner.options.join {
                        Toggle("合并独立网格 (--join-meshes)", isOn: $runner.options.joinMeshes)
                        Toggle("合并命名网格 (--join-named)", isOn: $runner.options.joinNamed)
                    }
                    Toggle("GPU 实例化 (--instance)", isOn: $runner.options.instance)
                    Toggle("材质调色板 (--palette)", isOn: $runner.options.palette)
                }

                Divider()

                Group {
                    Toggle("清理未引用资源 (--prune)", isOn: $runner.options.prune)
                    if runner.options.prune {
                        Toggle("清理未用顶点属性 (--prune-attributes)", isOn: $runner.options.pruneAttributes)
                        Toggle("单色纹理转材质因子 (--prune-solid-textures)", isOn: $runner.options.pruneSolidTextures)
                    }
                    Toggle("合并重复顶点 (--weld)", isOn: $runner.options.weld)
                    Toggle("重采样动画关键帧 (--resample)", isOn: $runner.options.resample)
                    Toggle("稀疏存储优化 (--sparse)", isOn: $runner.options.sparse)
                }

                Divider()

                HStack {
                    Text("顶点布局")
                    Spacer()
                    Picker("", selection: $runner.options.vertexLayout) {
                        ForEach(VertexLayout.allCases) { layout in
                            Text(layout.displayName).tag(layout)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                Toggle("详细日志 (--verbose)", isOn: $runner.options.verbose)

                VStack(alignment: .leading, spacing: 4) {
                    Text("自定义附加参数")
                    TextField("例如: --allow-net", text: $runner.options.extraFlags)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))
                }
            }
            .font(.caption)
            .padding(.top, 8)
        }
        .font(.caption.weight(.semibold))
    }
}
