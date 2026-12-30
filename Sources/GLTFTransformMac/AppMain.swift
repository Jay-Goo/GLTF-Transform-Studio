import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenFiles: (([URL]) -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        onOpenFiles?(urls)
    }
}

@main
struct GLTFTransformStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var envManager = EnvironmentManager()
    @StateObject private var runner = CompressionRunner()
    @StateObject private var previewState = PreviewState()
    @State private var showParametersSidebar = false

    var body: some Scene {
        WindowGroup("GLTF Transform Studio") {
            ContentView(
                envManager: envManager,
                runner: runner,
                previewState: previewState,
                showParametersSidebar: $showParametersSidebar
            )
            .onAppear {
                appDelegate.onOpenFiles = { urls in
                    runner.addFiles(
                        urls,
                        startImmediatelyIfReady: false,
                        toolchain: envManager.toolchain,
                        envStatus: envManager.status
                    )
                }
                if envManager.status == .idle {
                    envManager.checkAndEnsureInstalled()
                }
            }
            .onOpenURL { url in
                runner.addFiles(
                    [url],
                    startImmediatelyIfReady: false,
                    toolchain: envManager.toolchain,
                    envStatus: envManager.status
                )
            }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1280, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开 glTF / GLB 模型…") {
                    runner.pickInputFiles(toolchain: envManager.toolchain, envStatus: envManager.status)
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandMenu("操作") {
                Button("一键压缩") {
                    runner.startOneClickCompression(toolchain: envManager.toolchain, envStatus: envManager.status)
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!envManager.status.isReady || runner.isRunning || runner.pendingCount == 0)

                Button("独立窗口预览 3D 模型") {
                    openWindow(id: "model-preview")
                }
                .keyboardShortcut("p", modifiers: .command)

                Button(showParametersSidebar ? "收起参数设置" : "展开参数设置") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showParametersSidebar.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Divider()

                Button("重新检测环境") {
                    envManager.checkAndEnsureInstalled()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }

        Window("3D 模型预览", id: "model-preview") {
            StandalonePreviewWindowView(runner: runner, previewState: previewState)
        }
        .defaultSize(width: 900, height: 700)
    }
}
