import SwiftUI
import WebKit

enum PreviewSourceMode: String, CaseIterable, Identifiable {
    case compressed = "compressed"
    case original = "original"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .compressed: return "压缩后"
        case .original: return "原始模型"
        }
    }
}

@MainActor
final class PreviewState: ObservableObject {
    @Published var sourceMode: PreviewSourceMode = .compressed
}

final class ViewerSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "gltfstudio"

    private let viewerRootURL: URL?

    init(viewerRootURL: URL?) {
        self.viewerRootURL = viewerRootURL
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "ViewerScheme", code: 400))
            return
        }

        let path = requestURL.path
        let targetFileURL: URL?

        if path.hasPrefix("/viewer/") {
            let relative = String(path.dropFirst("/viewer/".count))
            if let root = viewerRootURL {
                let candidate = root.appendingPathComponent(relative).standardizedFileURL
                let rootStd = root.standardizedFileURL
                if candidate.path.hasPrefix(rootStd.path) {
                    targetFileURL = candidate
                } else {
                    targetFileURL = nil
                }
            } else {
                targetFileURL = nil
            }
        } else if path.hasPrefix("/fs/") {
            let fsPath = String(path.dropFirst("/fs".count))
            targetFileURL = URL(fileURLWithPath: fsPath).standardizedFileURL
        } else {
            targetFileURL = nil
        }

        guard let fileURL = targetFileURL,
              FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            let notFound = HTTPURLResponse(
                url: requestURL,
                statusCode: 404,
                httpVersion: "HTTP/1.1",
                headerFields: ["Access-Control-Allow-Origin": "*"]
            )!
            urlSchemeTask.didReceive(notFound)
            urlSchemeTask.didFinish()
            return
        }

        let mime = Self.mimeType(for: fileURL.pathExtension.lowercased())
        let headers: [String: String] = [
            "Content-Type": mime,
            "Content-Length": String(data.count),
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-store"
        ]
        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Synchronous local reads finish immediately; nothing pending to cancel.
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "wasm": return "application/wasm"
        case "css": return "text/css; charset=utf-8"
        case "glb": return "model/gltf-binary"
        case "gltf": return "model/gltf+json"
        case "bin": return "application/octet-stream"
        case "webp": return "image/webp"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "avif": return "image/avif"
        case "ktx2": return "image/ktx2"
        default: return "application/octet-stream"
        }
    }
}

struct ModelPreviewPayload: Equatable {
    let jobID: String
    let originalURL: URL?
    let originalSignature: String
    let compressedURL: URL?
    let compressedSignature: String
    let activeMode: PreviewSourceMode

    var modelIdentityToken: String {
        "\(jobID)|\(originalURL?.path ?? "")|\(originalSignature)|\(compressedURL?.path ?? "")|\(compressedSignature)"
    }
}

struct ModelPreviewWebView: NSViewRepresentable {
    let payload: ModelPreviewPayload?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let viewerRoot = Self.locateViewerDirectory()
        let schemeHandler = ViewerSchemeHandler(viewerRootURL: viewerRoot)
        config.setURLSchemeHandler(schemeHandler, forURLScheme: ViewerSchemeHandler.scheme)

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "viewerBridge")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView

        if let indexURL = URL(string: "\(ViewerSchemeHandler.scheme)://local/viewer/index.html") {
            webView.load(URLRequest(url: indexURL))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.apply(payload: payload)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "viewerBridge")
    }

    private static func locateViewerDirectory() -> URL? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Viewer", isDirectory: true),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("index.html").path) {
            return res
        }
        let devFallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Viewer", isDirectory: true)
        if FileManager.default.fileExists(atPath: devFallback.appendingPathComponent("index.html").path) {
            return devFallback
        }
        return nil
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var isViewerReady = false
        var pendingPayload: ModelPreviewPayload?
        var lastModelIdentityToken: String?
        var lastActiveMode: PreviewSourceMode?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            if type == "ready" {
                isViewerReady = true
                flushPending()
            }
        }

        func apply(payload: ModelPreviewPayload?) {
            pendingPayload = payload
            flushPending()
        }

        private func flushPending() {
            guard isViewerReady, let webView else { return }

            guard let payload = pendingPayload else {
                if lastModelIdentityToken != nil {
                    lastModelIdentityToken = nil
                    lastActiveMode = nil
                    webView.evaluateJavaScript("window.clearPreview && window.clearPreview();", completionHandler: nil)
                }
                return
            }

            // If only activeMode changed for the exact same job & files, switch instantaneously without reloading
            if lastModelIdentityToken == payload.modelIdentityToken {
                if lastActiveMode != payload.activeMode {
                    lastActiveMode = payload.activeMode
                    let js = "window.setActiveMode && window.setActiveMode('\(payload.activeMode.rawValue)');"
                    webView.evaluateJavaScript(js, completionHandler: nil)
                }
                return
            }

            lastModelIdentityToken = payload.modelIdentityToken
            lastActiveMode = payload.activeMode

            let dict: [String: Any] = [
                "jobId": payload.jobID,
                "originalUrl": Self.schemeURLString(for: payload.originalURL, version: payload.originalSignature) ?? NSNull(),
                "originalSignature": payload.originalSignature,
                "compressedUrl": Self.schemeURLString(for: payload.compressedURL, version: payload.compressedSignature) ?? NSNull(),
                "compressedSignature": payload.compressedSignature,
                "activeMode": payload.activeMode.rawValue
            ]

            guard let data = try? JSONSerialization.data(withJSONObject: dict),
                  let json = String(data: data, encoding: .utf8) else {
                return
            }

            let js = "window.syncJobModels && window.syncJobModels(\(json));"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        private static func schemeURLString(for fileURL: URL?, version: String) -> String? {
            guard let fileURL else { return nil }
            var components = URLComponents()
            components.scheme = ViewerSchemeHandler.scheme
            components.host = "local"
            components.path = "/fs" + fileURL.path
            if !version.isEmpty {
                components.queryItems = [URLQueryItem(name: "v", value: version)]
            }
            return components.string
        }
    }
}

struct ModelPreviewPanelView: View {
    let job: CompressionJob?
    @Binding var sourceMode: PreviewSourceMode
    var showStandaloneButton: Bool = true
    var onOpenStandalone: (() -> Void)? = nil

    private var canToggleCompressed: Bool {
        guard let job else { return false }
        return job.status == .succeeded && FileManager.default.fileExists(atPath: job.outputURL.path)
    }

    private var activeModelName: String {
        guard let job else { return "" }
        if sourceMode == .compressed && canToggleCompressed {
            return job.outputURL.lastPathComponent
        }
        return job.inputURL.lastPathComponent
    }

    private var previewPayload: ModelPreviewPayload? {
        guard let job else { return nil }
        let origSig = Self.fileSignature(for: job.inputURL, fallbackSize: job.originalSize)
        let hasCompressed = canToggleCompressed
        let compURL: URL? = hasCompressed ? job.outputURL : nil
        let compSig = hasCompressed ? Self.fileSignature(for: job.outputURL, fallbackSize: job.compressedSize ?? 0) : ""

        return ModelPreviewPayload(
            jobID: job.id.uuidString,
            originalURL: job.inputURL,
            originalSignature: origSig,
            compressedURL: compURL,
            compressedSignature: compSig,
            activeMode: sourceMode
        )
    }

    private static func fileSignature(for url: URL, fallbackSize: Int64) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return "\(fallbackSize)"
        }
        let mod = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? fallbackSize
        return "\(size)-\(mod)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("3D 预览", systemImage: "cube.fill")
                    .font(.caption.weight(.semibold))

                if job != nil {
                    Text(activeModelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if canToggleCompressed {
                    Picker("预览版本", selection: $sourceMode) {
                        ForEach(PreviewSourceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 145)
                } else if job != nil {
                    Text("原模型")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(Capsule())
                        .foregroundStyle(.secondary)
                }

                if showStandaloneButton, let onOpenStandalone {
                    Button(action: onOpenStandalone) {
                        Label("独立窗口", systemImage: "macwindow.on.rectangle")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("在独立窗口中预览 3D 模型 (⌘P)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ModelPreviewWebView(payload: previewPayload)
        }
        .clipShape(RoundedRectangle(cornerRadius: showStandaloneButton ? 8 : 0))
        .overlay {
            if showStandaloneButton {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
            }
        }
    }
}

struct StandalonePreviewWindowView: View {
    @ObservedObject var runner: CompressionRunner
    @ObservedObject var previewState: PreviewState

    private var selectedJob: CompressionJob? {
        if let selectedID = runner.selectedJobID {
            return runner.jobs.first(where: { $0.id == selectedID })
        }
        return runner.jobs.first
    }

    var body: some View {
        ModelPreviewPanelView(
            job: selectedJob,
            sourceMode: $previewState.sourceMode,
            showStandaloneButton: false
        )
        .frame(minWidth: 680, minHeight: 520)
    }
}
