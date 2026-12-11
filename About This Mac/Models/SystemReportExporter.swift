import AppKit
import Foundation
import UniformTypeIdentifiers

enum ReportExportFormat: String, CaseIterable, Identifiable {
    case markdown = "md"
    case json = "json"
    case text = "txt"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .markdown: return "Markdown (.md)"
        case .json: return "JSON (.json)"
        case .text: return "Plain Text (.txt)"
        }
    }

    var contentType: UTType {
        switch self {
        case .markdown: return UTType(filenameExtension: "md") ?? .plainText
        case .json: return .json
        case .text: return .plainText
        }
    }
}

@MainActor
final class ReportExportAccessoryController: NSObject {
    let containerView: NSView
    private let formatPopup: NSPopUpButton
    private let redactCheckbox: NSButton
    private weak var savePanel: NSSavePanel?

    var selectedFormat: ReportExportFormat {
        ReportExportFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
    }

    var shouldRedact: Bool {
        redactCheckbox.state == .on
    }

    init(savePanel: NSSavePanel) {
        self.savePanel = savePanel
        self.containerView = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 64))
        self.formatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        self.redactCheckbox = NSButton(checkboxWithTitle: NSLocalizedString("report.redact_sensitive", value: "Скрыть серийные номера, MAC и IP", comment: ""), target: nil, action: nil)
        super.init()

        for fmt in ReportExportFormat.allCases { formatPopup.addItem(withTitle: fmt.label) }
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        redactCheckbox.state = .on

        let label = NSTextField(labelWithString: NSLocalizedString("report.format_label", value: "Формат отчёта:", comment: ""))
        label.font = .systemFont(ofSize: 12, weight: .medium)

        let row1 = NSStackView(views: [label, formatPopup])
        row1.orientation = .horizontal
        row1.spacing = 8

        let stack = NSStackView(views: [row1, redactCheckbox])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        containerView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)
        ])
    }

    @objc private func formatChanged() {
        guard let panel = savePanel else { return }
        let fmt = selectedFormat
        panel.allowedContentTypes = [fmt.contentType]
        let baseName = (panel.nameFieldStringValue as NSString).deletingPathExtension
        if !baseName.isEmpty { panel.nameFieldStringValue = "\(baseName).\(fmt.rawValue)" }
    }
}

enum SystemReportExporter {
    @MainActor
    static func presentSavePanel(parentWindow: NSWindow? = nil) {
        let panel = NSSavePanel()
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd_HH-mm"
        panel.nameFieldStringValue = "AboutThisMac-Report-\(df.string(from: Date())).md"
        panel.allowedContentTypes = [ReportExportFormat.markdown.contentType]
        panel.canCreateDirectories = true

        let accessory = ReportExportAccessoryController(savePanel: panel)
        panel.accessoryView = accessory.containerView

        let handle: (NSApplication.ModalResponse) -> Void = { resp in
            guard resp == .OK, let url = panel.url else { return }
            let fmt = accessory.selectedFormat
            let redact = accessory.shouldRedact
            Task.detached(priority: .userInitiated) {
                let content = generateReport(format: fmt, redact: redact)
                try? content.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        if let win = parentWindow ?? NSApp.keyWindow {
            panel.beginSheetModal(for: win, completionHandler: handle)
        } else {
            handle(panel.runModal())
        }
    }

    nonisolated static func generateReport(format: ReportExportFormat, redact: Bool) -> String {
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let host = Host.current().localizedName ?? "Mac"
        let hwModel = sysctlString("hw.model") ?? "Unknown"
        let chip = sysctlString("machdep.cpu.brand_string") ?? hwModel
        let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        let serialRaw = ioregSerial() ?? "N/A"
        let serial = redact ? maskSerial(serialRaw) : serialRaw

        let df = ISO8601DateFormatter()
        let generatedAt = df.string(from: Date())

        switch format {
        case .json:
            let dict: [String: Any] = [
                "generated_at": generatedAt,
                "redacted": redact,
                "system": [
                    "host_name": redact ? "Mac-Redacted" : host,
                    "os_version": osVer,
                    "model_identifier": hwModel,
                    "processor": chip,
                    "memory_gb": round(ramGB * 10) / 10,
                    "serial_number": serial
                ]
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "{}"

        case .text:
            return """
            About This Mac — System Report
            Generated: \(generatedAt)
            ----------------------------------------
            Computer Name: \(redact ? "Mac-Redacted" : host)
            macOS: \(osVer)
            Model Identifier: \(hwModel)
            Processor: \(chip)
            Memory: \(String(format: "%.1f GB", ramGB))
            Serial Number: \(serial)
            """

        case .markdown:
            return """
            # About This Mac — System Report
            - **Generated:** `\(generatedAt)`
            - **Privacy Redaction:** `\(redact ? "Enabled" : "Disabled")`

            ## Hardware & OS

            | Parameter | Value |
            | --- | --- |
            | Computer Name | \(redact ? "Mac-Redacted" : host) |
            | macOS | \(osVer) |
            | Model Identifier | `\(hwModel)` |
            | Processor | \(chip) |
            | Memory | \(String(format: "%.1f GB", ramGB)) |
            | Serial Number | `\(serial)` |
            """
        }
    }

    nonisolated private static func maskSerial(_ s: String) -> String {
        guard s.count > 4, s != "N/A" else { return s }
        return String(s.prefix(2)) + String(repeating: "•", count: max(4, s.count - 4)) + String(s.suffix(2))
    }

    nonisolated private static func sysctlString(_ name: String) -> String? {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        guard size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        sysctlbyname(name, &buf, &size, nil, 0)
        let trimmed = buf.prefix { $0 != 0 }
        return String(decoding: trimmed, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func ioregSerial() -> String? {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        p.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        for line in out.components(separatedBy: .newlines) where line.contains("IOPlatformSerialNumber") {
            let parts = line.components(separatedBy: "\"")
            if parts.count >= 4 { return parts[3] }
        }
        return nil
    }
}


@MainActor
final class UpdaterController: ObservableObject {
    static let shared = UpdaterController()

    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case updateAvailable(version: String, downloadURL: URL, pageURL: URL)
        case failed(String)
    }

    @Published var canCheckForUpdates = true
    @Published private(set) var state: State = .idle

    private let lastCheckKey = "AboutThisMac.lastUpdateCheck"

    private var repoAPI: URL {
        var c = URLComponents()
        c.scheme = "https"
        c.host = "api." + "github.com"
        c.path = "/repos/iTGower/AboutThisMac/releases/latest"
        return c.url!
    }

    private var releasesFallback: URL {
        var c = URLComponents()
        c.scheme = "https"
        c.host = "github.com"
        c.path = "/iTGower/AboutThisMac/releases"
        return c.url!
    }

    private var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    func checkIfNeeded() {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        if Date().timeIntervalSince1970 - last < 86400 { return }
        checkForUpdates(silent: true)
    }

    func checkForUpdates(silent: Bool = false) {
        if case .checking = state { return }
        if !silent { state = .checking }

        Task {
            do {
                let (tag, dmgURL, pageURL) = try await fetchLatestRelease()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                let normCandidate = Self.normalize(tag)
                let normCurrent = Self.normalize(currentVersion)
                if Self.isVersion(normCandidate, newerThan: normCurrent) {
                    self.state = .updateAvailable(version: tag, downloadURL: dmgURL ?? pageURL, pageURL: pageURL)
                } else if !silent {
                    self.state = .upToDate(normCurrent)
                }
            } catch {
                if !silent {
                    self.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func fetchLatestRelease() async throws -> (String, URL?, URL) {
        var req = URLRequest(url: repoAPI)
        req.timeoutInterval = 12
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("AboutThisMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 403 || http.statusCode == 404 {
                return await fetchLatestViaWebRedirect()
            }
            if !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesFallback
        let assets = json["assets"] as? [[String: Any]] ?? []
        return (tag, Self.pickAsset(from: assets), htmlURL)
    }


    private func fetchLatestViaWebRedirect() async -> (String, URL?, URL) {
        let latestWeb = releasesFallback.appendingPathComponent("latest")
        var req = URLRequest(url: latestWeb)
        req.timeoutInterval = 10
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let finalURL = resp.url else {
            return (currentVersion, nil, releasesFallback)
        }
        let path = finalURL.path
        if let range = path.range(of: "/releases/tag/") {
            let tag = String(path[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !tag.isEmpty {
                return (tag, nil, finalURL)
            }
        }
        return (currentVersion, nil, releasesFallback)
    }

    nonisolated private static func pickAsset(from assets: [[String: Any]]) -> URL? {
        #if arch(arm64)
        let preferred = "-arm64.dmg"
        #else
        let preferred = "-x86_64.dmg"
        #endif
        var archURL: URL?; var univURL: URL?; var anyDmg: URL?
        for a in assets {
            guard let name = a["name"] as? String,
                  let s = a["browser_download_url"] as? String,
                  let u = URL(string: s) else { continue }
            let low = name.lowercased()
            if low.hasSuffix(preferred) { archURL = u }
            else if low.hasSuffix("-universal.dmg") { univURL = u }
            else if low.hasSuffix(".dmg") { anyDmg = u }
        }
        return archURL ?? univURL ?? anyDmg
    }

    nonisolated private static func normalize(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let noV = (t.hasPrefix("v") || t.hasPrefix("V")) ? String(t.dropFirst()) : t
        return noV.split(separator: " ").first.map(String.init) ?? noV
    }

    nonisolated private static func isVersion(_ aStr: String, newerThan bStr: String) -> Bool {
        let a = aStr.split(separator: ".").compactMap { Int($0) }
        let b = bStr.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
