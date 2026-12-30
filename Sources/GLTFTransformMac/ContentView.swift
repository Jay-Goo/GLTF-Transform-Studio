import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct ContentView: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var envManager: EnvironmentManager
    @ObservedObject var runner: CompressionRunner
    @ObservedObject var previewState: PreviewState
    @Binding var showParametersSidebar: Bool

    @State private var isDropTargeted = false
    @State private var copiedCommand = false
    @State private var showLogs = true

    private var selectedJob: CompressionJob? {
        if let selectedID = runner.selectedJobID {
            return runner.jobs.first(where: { $0.id == selectedID })
        }
        return runner.jobs.first
    }

    var body: some View {
        VStack(spacing: 0) {
            EnvironmentBannerView(
                envManager: envManager,
                showParametersSidebar: $showParametersSidebar
            )

            HSplitView {
                leftWorkspace
                    .frame(minWidth: 380, idealWidth: 440, maxWidth: 560, maxHeight: .infinity)

                previewWorkspace
                    .frame(minWidth: 380, idealWidth: 520, maxWidth: .infinity, maxHeight: .infinity)

                if showParametersSidebar {
                    ParametersSidebarView(runner: runner) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showParametersSidebar = false
                        }
                    }
                    .frame(minWidth: 290, idealWidth: 325, maxWidth: 380, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 1020, minHeight: 680)
    }

    private var leftWorkspace: some View {
        VStack(spacing: 12) {
            dropZoneCard
            commandPreviewBar

            VSplitView {
                jobQueueSection
                    .frame(minHeight: 150, idealHeight: 240, maxHeight: .infinity)

                logDrawerSection
                    .frame(minHeight: showLogs ? 110 : 34, idealHeight: showLogs ? 140 : 34)
            }
        }
        .padding(14)
    }

    private var previewWorkspace: some View {
        ModelPreviewPanelView(
            job: selectedJob,
            sourceMode: $previewState.sourceMode,
            showStandaloneButton: true,
            onOpenStandalone: {
                openWindow(id: "model-preview")
            }
        )
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
    }

    private var dropZoneCard: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.5, dash: [7, 5])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor).opacity(0.6))
                    )

                VStack(spacing: 7) {
                    Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "cube.transparent")
                        .font(.system(size: 28))
                        .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)

                    Text("将 .glb / .gltf 模型拖放到此处")
                        .font(.headline)

                    Text("默认：Draco 几何 + WebP 纹理 + 1024px")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Button {
                            runner.pickInputFiles(toolchain: envManager.toolchain, envStatus: envManager.status)
                        } label: {
                            Label("选择文件", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)

                        if runner.isRunning {
                            Button {
                                runner.cancelCurrentCompression()
                            } label: {
                                Label("停止压缩", systemImage: "stop.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        } else {
                            Button {
                                if runner.pendingCount == 0 {
                                    runner.pickInputFiles(toolchain: envManager.toolchain, envStatus: envManager.status)
                                } else {
                                    runner.startOneClickCompression(
                                        toolchain: envManager.toolchain,
                                        envStatus: envManager.status
                                    )
                                }
                            } label: {
                                Label(
                                    runner.pendingCount > 0 ? "一键压缩 (\(runner.pendingCount))" : "一键压缩",
                                    systemImage: "bolt.fill"
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!envManager.status.isReady)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 12)
            }
            .frame(height: 145)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }
        }
    }

    private var commandPreviewBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .foregroundStyle(.secondary)
                .font(.caption)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(runner.currentCommandPreview)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(1)
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(runner.currentCommandPreview, forType: .string)
                copiedCommand = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copiedCommand = false
                }
            } label: {
                Label(copiedCommand ? "已复制" : "复制", systemImage: copiedCommand ? "checkmark" : "doc.on.doc")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    private var jobQueueSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("任务列表 (\(runner.jobs.count))")
                    .font(.subheadline.weight(.semibold))

                if runner.totalSavedBytes > 0 {
                    Text("省 \(CompressionRunner.formatByteCount(runner.totalSavedBytes))")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.15))
                        .foregroundStyle(.green)
                        .clipShape(Capsule())
                }

                Spacer()

                if !runner.jobs.isEmpty {
                    Button("清空已完成") {
                        runner.clearFinishedJobs()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            if runner.jobs.isEmpty {
                VStack(spacing: 6) {
                    Text("暂无模型任务")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("拖入 .glb / .gltf 文件后可直接在右侧预览并一键压缩")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                List(runner.jobs, selection: $runner.selectedJobID) { job in
                    JobRowView(
                        job: job,
                        onEditOutput: { runner.pickOutputPathForJob(job.id) },
                        onRetry: { runner.retryJob(job.id, toolchain: envManager.toolchain, envStatus: envManager.status) },
                        onRemove: { runner.removeJob(job.id) }
                    )
                    .tag(job.id)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                )
            }
        }
    }

    private var logDrawerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showLogs.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: showLogs ? "chevron.down" : "chevron.right")
                            .font(.caption2)
                        Text("执行日志")
                            .font(.caption.weight(.semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                if let job = selectedJob {
                    Text(job.inputURL.lastPathComponent)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if showLogs {
                let logLines: [String] = {
                    if let job = selectedJob {
                        let lines = job.logOutput
                            .components(separatedBy: .newlines)
                            .filter { !$0.isEmpty }
                        return lines.isEmpty ? ["等待开始执行..."] : lines
                    }
                    return ["选择任务后可在此查看 gltf-transform 实时输出日志。"]
                }()

                LogScrollView(lines: logLines)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 2)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var matched = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let directURL = item as? URL {
                        url = directURL
                    } else {
                        url = nil
                    }
                    guard let fileURL = url else { return }
                    Task { @MainActor in
                        runner.addFiles(
                            [fileURL],
                            startImmediatelyIfReady: false,
                            toolchain: envManager.toolchain,
                            envStatus: envManager.status
                        )
                    }
                }
            }
        }
        return matched
    }
}

private struct JobRowView: View {
    let job: CompressionJob
    let onEditOutput: () -> Void
    let onRetry: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            statusIcon

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(job.inputURL.lastPathComponent)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)

                    Text("→")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(job.outputURL.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(CompressionRunner.formatByteCount(job.originalSize))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let compressed = job.compressedSize {
                        Text("→ \(CompressionRunner.formatByteCount(compressed))")
                            .font(.caption2.weight(.medium))
                    }

                    if let pct = job.savedPercentage {
                        let signText = pct >= 0
                            ? String(format: "-%.1f%%", pct)
                            : String(format: "+%.1f%%", abs(pct))
                        Text(signText)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background((pct >= 0 ? Color.green : Color.orange).opacity(0.15))
                            .foregroundStyle(pct >= 0 ? .green : .orange)
                            .clipShape(Capsule())
                    }

                    if let duration = job.durationSeconds {
                        Text(String(format: "%.1fs", duration))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    if case let .failed(reason) = job.status {
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }
            }

            Spacer()

            HStack(spacing: 5) {
                if job.status == .pending {
                    Button("改输出", action: onEditOutput)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }

                if job.status == .succeeded {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([job.outputURL])
                    } label: {
                        Image(systemName: "magnifyingglass.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("在访达中显示")
                }

                if case .failed = job.status {
                    Button(action: onRetry) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("重试")
                } else if job.status == .cancelled || job.status == .succeeded {
                    Button(action: onRetry) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("使用当前参数重新压缩")
                }

                if job.status != .running {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("移除")
                }
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.status {
        case .pending:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        case .running:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "slash.circle")
                .foregroundStyle(.orange)
        }
    }
}
