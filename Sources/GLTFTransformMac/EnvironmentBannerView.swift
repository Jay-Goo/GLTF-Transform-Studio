import SwiftUI

struct EnvironmentBannerView: View {
    @ObservedObject var envManager: EnvironmentManager
    @Binding var showParametersSidebar: Bool
    @State private var showDetailsPopover = false
    @State private var showInstallLogs = true

    var body: some View {
        VStack(spacing: 0) {
            switch envManager.status {
            case .idle, .checking:
                checkingBanner

            case let .installing(stage, progress, detail):
                installingCard(stage: stage, progress: progress, detail: detail)

            case let .ready(version, binaryPath, nodePath, managedByApp):
                readyBar(
                    version: version,
                    binaryPath: binaryPath,
                    nodePath: nodePath,
                    managedByApp: managedByApp
                )

            case let .failed(message):
                failedCard(message: message)
            }
        }
    }

    private var checkingBanner: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("正在检测 gltf-transform 与 Node.js 环境...")
                .font(.subheadline.weight(.medium))
            Spacer()
            Text(CPUArchitecture.current.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
            parametersToggleButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var parametersToggleButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                showParametersSidebar.toggle()
            }
        } label: {
            Label("压缩参数", systemImage: "slider.horizontal.3")
                .font(.caption)
        }
        .buttonStyle(.bordered)
        .tint(showParametersSidebar ? .accentColor : nil)
        .controlSize(.small)
        .help(showParametersSidebar ? "隐藏压缩参数 (⌥⌘S)" : "展开压缩参数 (⌥⌘S)")
    }

    private func installingCard(stage: String, progress: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stage)
                        .font(.headline)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.tint)

                Button("取消") {
                    envManager.cancelActiveOperation()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                parametersToggleButton
            }

            ProgressView(value: progress, total: 1.0)
                .progressViewStyle(.linear)

            HStack {
                Toggle("显示安装日志", isOn: $showInstallLogs)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Spacer()
                Text("支持 Apple Silicon & Intel 自动适配")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if showInstallLogs {
                LogScrollView(lines: envManager.installLogs)
                    .frame(height: 120)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private func readyBar(
        version: String,
        binaryPath: String,
        nodePath: String,
        managedByApp: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(.green)
                .frame(width: 8, height: 8)
            Text("gltf-transform v\(version) 已就绪")
                .font(.subheadline.weight(.medium))

            Text(managedByApp ? "内置环境" : "系统环境")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.12))
                .foregroundStyle(Color.accentColor)
                .clipShape(Capsule())

            Text(CPUArchitecture.current.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                showDetailsPopover.toggle()
            } label: {
                Label("环境管理", systemImage: "gearshape")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showDetailsPopover, arrowEdge: .bottom) {
                EnvironmentDetailsPopover(
                    envManager: envManager,
                    version: version,
                    binaryPath: binaryPath,
                    nodePath: nodePath,
                    managedByApp: managedByApp,
                    isPresented: $showDetailsPopover
                )
            }

            parametersToggleButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private func failedCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("gltf-transform 环境未就绪")
                        .font(.headline)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("手动选择路径") {
                    envManager.chooseCustomBinary()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("自动安装 / 重试") {
                    envManager.checkAndEnsureInstalled()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                parametersToggleButton
            }

            if !envManager.installLogs.isEmpty {
                LogScrollView(lines: envManager.installLogs)
                    .frame(height: 110)
            }
        }
        .padding(14)
        .background(Color.orange.opacity(0.08))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}

private struct EnvironmentDetailsPopover: View {
    @ObservedObject var envManager: EnvironmentManager
    let version: String
    let binaryPath: String
    let nodePath: String
    let managedByApp: Bool
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("环境详情")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    Text("CPU 架构:").foregroundStyle(.secondary)
                    Text(CPUArchitecture.current.rawValue)
                }
                GridRow {
                    Text("CLI 版本:").foregroundStyle(.secondary)
                    Text("v\(version) (\(managedByApp ? "应用内置" : "系统路径"))")
                }
                GridRow {
                    Text("CLI 路径:").foregroundStyle(.secondary)
                    Text(binaryPath)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                GridRow {
                    Text("Node 路径:").foregroundStyle(.secondary)
                    Text(nodePath)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .font(.caption)

            Divider()

            HStack(spacing: 8) {
                Button("重新检测") {
                    isPresented = false
                    envManager.recheckOnly()
                }
                Button("安装/更新内置 CLI") {
                    isPresented = false
                    envManager.installOrUpdateInAppPrefix()
                }
                Button("指定路径…") {
                    isPresented = false
                    envManager.chooseCustomBinary()
                }
                if !envManager.customBinaryPath.isEmpty {
                    Button("清除自定义") {
                        isPresented = false
                        envManager.clearCustomBinary()
                    }
                }
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: 440)
    }
}

struct LogScrollView: View {
    let lines: [String]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(idx)
                    }
                }
                .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
            )
            .onChange(of: lines.count) { _ in
                if let last = lines.indices.last {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
    }
}
