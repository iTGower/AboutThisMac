import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

enum ReportExportFormat: String, CaseIterable, Identifiable {
    case markdown = "md", json = "json", text = "txt"
    var id: String { rawValue }
    var label: String { self == .markdown ? "Markdown (.md)" : (self == .json ? "JSON (.json)" : "Plain Text (.txt)") }
    var contentType: UTType { self == .json ? .json : (self == .markdown ? (UTType(filenameExtension: "md") ?? .plainText) : .plainText) }
}

@MainActor
final class ReportExportAccessoryController: NSObject {
    let containerView = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 64))
    private let formatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let redactCheckbox = NSButton(checkboxWithTitle: NSLocalizedString("report.redact_sensitive", value: "Скрыть серийные номера, MAC и IP", comment: ""), target: nil, action: nil)
    private weak var savePanel: NSSavePanel?
    var selectedFormat: ReportExportFormat { ReportExportFormat.allCases[max(0, formatPopup.indexOfSelectedItem)] }
    var shouldRedact: Bool { redactCheckbox.state == .on }

    init(savePanel: NSSavePanel) {
        self.savePanel = savePanel; super.init()
        for fmt in ReportExportFormat.allCases { formatPopup.addItem(withTitle: fmt.label) }
        formatPopup.target = self; formatPopup.action = #selector(formatChanged); redactCheckbox.state = .on
        let lbl = NSTextField(labelWithString: NSLocalizedString("report.format_label", value: "Формат отчёта:", comment: ""))
        lbl.font = .systemFont(ofSize: 12, weight: .medium)
        let r1 = NSStackView(views: [lbl, formatPopup]); r1.orientation = .horizontal; r1.spacing = 8
        let st = NSStackView(views: [r1, redactCheckbox]); st.orientation = .vertical; st.alignment = .leading; st.spacing = 8
        st.translatesAutoresizingMaskIntoConstraints = false; containerView.addSubview(st)
        NSLayoutConstraint.activate([st.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 14), st.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -14), st.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)])
    }
    @objc private func formatChanged() {
        guard let panel = savePanel else { return }; let fmt = selectedFormat; panel.allowedContentTypes = [fmt.contentType]
        let base = (panel.nameFieldStringValue as NSString).deletingPathExtension
        if !base.isEmpty { panel.nameFieldStringValue = "\(base).\(fmt.rawValue)" }
    }
}

enum SystemReportExporter {
    @MainActor
    static func presentSavePanel(parentWindow: NSWindow? = nil) {
        let panel = NSSavePanel(); let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd_HH-mm"
        panel.nameFieldStringValue = "AboutThisMac-Report-\(df.string(from: Date())).md"
        panel.allowedContentTypes = [ReportExportFormat.markdown.contentType]; panel.canCreateDirectories = true
        let acc = ReportExportAccessoryController(savePanel: panel); panel.accessoryView = acc.containerView
        let done: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .OK, let url = panel.url else { return }
            let fmt = acc.selectedFormat; let red = acc.shouldRedact
            Task.detached(priority: .userInitiated) { try? generateReport(format: fmt, redact: red).write(to: url, atomically: true, encoding: .utf8) }
        }
        if let w = parentWindow ?? NSApp.keyWindow { panel.beginSheetModal(for: w, completionHandler: done) } else { done(panel.runModal()) }
    }

    nonisolated static func generateReport(format: ReportExportFormat, redact: Bool) -> String {
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let host = redact ? "Mac-Redacted" : (Host.current().localizedName ?? "Mac")
        let hwModel = sysctlString("hw.model") ?? "Unknown"
        let chip = sysctlString("machdep.cpu.brand_string") ?? hwModel
        let cores = ProcessInfo.processInfo.processorCount
        let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        let serial = redact ? maskSerial(ioregSerial() ?? "N/A") : (ioregSerial() ?? "N/A")
        let generatedAt = ISO8601DateFormatter().string(from: Date())
        let displays = collectDisplays(); let audio = collectAudio(); let bt = collectBluetooth()
        let network = collectNetwork(redact: redact); let storage = collectStorage()
        let buses = StorageHardwareInspector.collectOpticalAndThunderbolt()

        if format == .json {
            let dict: [String: Any] = ["generated_at": generatedAt, "redacted": redact, "system": ["host_name": host, "os_version": osVer, "model_identifier": hwModel, "processor": "\(chip) (\(cores) cores)", "memory_gb": round(ramGB * 10) / 10, "serial_number": serial], "displays": displays, "audio": audio, "bluetooth": bt, "network": network, "storage_volumes": storage, "thunderbolt_buses": buses.tb.map { ["name": $0.name, "speed": $0.speed ?? "—"] }, "optical_drives": buses.optical.map { ["name": $0.name, "interconnect": $0.interconnect] }]
            if let d = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]), let s = String(data: d, encoding: .utf8) { return s }
            return "{}"
        }
        let isMD = format == .markdown
        var lines: [String] = isMD
            ? ["# About This Mac — System Report", "", "- **Generated:** `\(generatedAt)`", "- **Privacy Redaction:** `\(redact ? "Enabled" : "Disabled")`", "", "## Hardware & OS", "", "| Parameter | Value |", "| :--- | :--- |", "| Computer Name | \(host) |", "| macOS | \(osVer) |", "| Model | `\(hwModel)` |", "| Processor | \(chip) (\(cores) cores) |", "| Memory | \(String(format: "%.1f GB", ramGB)) |", "| Serial Number | `\(serial)` |"]
            : ["About This Mac — System Report (\(generatedAt))", "Computer: \(host) | macOS: \(osVer) | Model: \(hwModel)", "CPU: \(chip) (\(cores) cores) | RAM: \(String(format: "%.1f GB", ramGB)) | Serial: \(serial)"]
        for (title, items) in [("Displays", displays), ("Audio", audio), ("Bluetooth", bt), ("Network", network), ("Storage & Peripherals", storage)] {
            lines.append(isMD ? "\n## \(title)\n" : "\n=== \(title.uppercased()) ===")
            lines.append(contentsOf: items.isEmpty ? ["- None"] : items.map { "- \(isMD ? $0 : $0.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: ""))" })
        }
        for b in buses.tb { lines.append("- \(b.name): \(b.speed ?? "40 Gb/s")") }
        for o in buses.optical { lines.append("- \(o.name) (\(o.interconnect))") }
        return lines.joined(separator: "\n")
    }

    nonisolated private static func collectDisplays() -> [String] {
        guard let root = profilerJSON("SPDisplaysDataType"), let gpus = root["SPDisplaysDataType"] as? [[String: Any]] else { return [] }
        return gpus.flatMap { gpu -> [String] in
            var out = ["**Graphics:** \((gpu["sppci_model"] as? String) ?? "GPU")"]
            for d in (gpu["spdisplays_ndrvs"] as? [[String: Any]]) ?? [] { out.append("**\((d["_name"] as? String) ?? "Display")** — \((d["_spdisplays_resolution"] as? String) ?? (d["spdisplays_resolution"] as? String) ?? "")") }
            return out
        }
    }

    nonisolated private static func collectAudio() -> [String] {
        guard let root = profilerJSON("SPAudioDataType"), let items = root["SPAudioDataType"] as? [[String: Any]] else { return [] }
        return items.flatMap { ($0["_items"] as? [[String: Any]]) ?? [$0] }.compactMap { d in
            guard let name = d["_name"] as? String, name != "SPAudioDataType" else { return nil }
            return "**\(name)** \([(d["coreaudio_device_manufacturer"] as? String) ?? "", d["coreaudio_device_srate"].map { "\($0) Hz" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))"
        }
    }

    nonisolated private static func collectBluetooth() -> [String] {
        guard let root = profilerJSON("SPBluetoothDataType"), let items = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return items.flatMap { b in ["device_connected", "device_not_connected"].flatMap { key in ((b[key] as? [[String: Any]]) ?? []).flatMap { entry in entry.map { name, raw in
            let batt = ((raw as? [String: Any])?["device_batteryLevelMain"] as? String) ?? ""
            return "**\(name)** (\(key == "device_connected" ? "Connected" : "Paired")\(batt.isEmpty ? "" : ", Battery: \(batt)"))"
        }}}}
    }

    nonisolated private static func collectNetwork(redact: Bool) -> [String] {
        guard let root = profilerJSON("SPNetworkDataType"), let items = root["SPNetworkDataType"] as? [[String: Any]] else { return [] }
        return items.compactMap { n in
            let name = (n["_name"] as? String) ?? "Interface"; let bsd = (n["interface"] as? String) ?? ""
            let ipv4 = ((n["IPv4"] as? [String: Any])?["Addresses"] as? [String])?.first
            guard ipv4 != nil || !bsd.isEmpty else { return nil }
            let ipText = ipv4.map { redact ? "•••.•••.•••.\($0.split(separator: ".").last ?? "x")" : $0 } ?? "Inactive"
            let dns = ((n["DNS"] as? [String: Any])?["ServerAddresses"] as? [String])?.joined(separator: ", ")
            return "**\(name)** (`\(bsd)`): IP `\(ipText)`\(dns.map { " · DNS: `\($0)`" } ?? "")"
        }
    }

    nonisolated private static func collectStorage() -> [String] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeLocalizedFormatDescriptionKey]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else { return [] }
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), let name = v.volumeName, let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let free = ByteCountFormatter.string(fromByteCount: v.volumeAvailableCapacityForImportantUsage ?? 0, countStyle: .file)
            let tot = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
            let oc = StorageHardwareInspector.efiPartition(forMountPoint: url.path)?.openCoreVersion.map { " · \($0)" } ?? ""
            let tel = StorageHardwareInspector.liveSmartTelemetry(forMountPoint: url.path)
            let tempStr = tel?.temperatureCelsius != nil ? " · \(tel!.temperatureCelsius!) °C" : ""
            let lifeStr = tel?.lifeRemainingPercent != nil ? " · Health \(tel!.lifeRemainingPercent!)%" : ""
            return "**\(name)** (`\(url.path)`) — \(v.volumeLocalizedFormatDescription ?? "APFS"): \(free) free / \(tot) total\(tempStr)\(lifeStr)\(oc)"
        }
    }

    nonisolated private static func profilerJSON(_ dataType: String) -> [String: Any]? {
        let p = Process(); let pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler"); p.arguments = [dataType, "-json"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return nil }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    nonisolated private static func maskSerial(_ s: String) -> String {
        guard s.count > 4, s != "N/A" else { return s }
        return String(s.prefix(2)) + String(repeating: "•", count: max(4, s.count - 4)) + String(s.suffix(2))
    }

    nonisolated private static func sysctlString(_ name: String) -> String? {
        var size = 0; sysctlbyname(name, nil, &size, nil, 0); guard size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size); sysctlbyname(name, &buf, &size, nil, 0)
        return String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func ioregSerial() -> String? {
        let p = Process(); let pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg"); p.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return nil }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""; p.waitUntilExit()
        for line in out.components(separatedBy: .newlines) where line.contains("IOPlatformSerialNumber") {
            let parts = line.components(separatedBy: "\""); if parts.count >= 4 { return parts[3] }
        }
        return nil
    }
}

@MainActor
final class UpdaterController: ObservableObject {
    static let shared = UpdaterController()
    enum State: Equatable {
        case idle, checking, upToDate(String)
        case updateAvailable(version: String, notes: String, downloadURL: URL, pageURL: URL)
        case failed(String)
    }
    @Published var canCheckForUpdates = true
    @Published private(set) var state: State = .idle
    private let lastCheckKey = "AboutThisMac.lastUpdateCheck"
    private let skippedVersionKey = "AboutThisMac.skippedVersion"
    private var repoAPI: URL { var c = URLComponents(); c.scheme = "https"; c.host = "api." + "github.com"; c.path = "/repos/iTGower/AboutThisMac/releases/latest"; return c.url! }
    private var releasesFallback: URL { var c = URLComponents(); c.scheme = "https"; c.host = "github.com"; c.path = "/iTGower/AboutThisMac/releases"; return c.url! }
    private var currentVersion: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0" }

    func checkIfNeeded() {
        if Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: lastCheckKey) < 86400 { return }
        checkForUpdates(silent: true)
    }

    func checkForUpdates(silent: Bool = false) {
        if case .checking = state { return }
        if !silent { state = .checking }
        Task {
            do {
                let (tag, notes, dmgURL, pageURL) = try await fetchLatestRelease()
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
                let nc = Self.normalize(tag); let cur = Self.normalize(currentVersion)
                if Self.isVersion(nc, newerThan: cur) {
                    let targetURL = dmgURL ?? pageURL
                    self.state = .updateAvailable(version: tag, notes: notes, downloadURL: targetURL, pageURL: pageURL)
                    let skipped = UserDefaults.standard.string(forKey: skippedVersionKey) ?? ""
                    if !silent || skipped != tag {
                        self.presentUpdateDialog(version: tag, notes: notes, downloadURL: targetURL, pageURL: pageURL)
                    }
                } else if !silent {
                    self.state = .upToDate(cur)
                }
            } catch {
                if !silent { self.state = .failed(error.localizedDescription) }
            }
        }
    }

    private func fetchLatestRelease() async throws -> (String, String, URL?, URL) {
        var req = URLRequest(url: repoAPI); req.timeoutInterval = 12
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("AboutThisMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 403 || http.statusCode == 404 {
                return await fetchLatestViaWebRedirect()
            }
            if !(200...299).contains(http.statusCode) { throw URLError(.badServerResponse) }
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { throw URLError(.cannotParseResponse) }
        let body = (json["body"] as? String) ?? ""
        let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesFallback
        return (tag, body, Self.pickAsset(from: json["assets"] as? [[String: Any]] ?? []), htmlURL)
    }

    private func fetchLatestViaWebRedirect() async -> (String, String, URL?, URL) {
        var req = URLRequest(url: releasesFallback.appendingPathComponent("latest")); req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let finalURL = resp.url else {
            return (currentVersion, "", nil, releasesFallback)
        }
        let path = finalURL.path
        guard let r = path.range(of: "/releases/tag/") else {
            return (currentVersion, "", nil, releasesFallback)
        }
        let tag = String(path[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !tag.isEmpty else {
            return (currentVersion, "", nil, releasesFallback)
        }

        let html = String(data: data, encoding: .utf8) ?? ""
        let notes = Self.extractReleaseBodyFromHTML(html)
        var dmgURL = Self.extractDmgURLFromHTML(html, tag: tag)

        if dmgURL == nil {
            let assetsURL = releasesFallback.appendingPathComponent("expanded_assets").appendingPathComponent(tag)
            var aReq = URLRequest(url: assetsURL); aReq.timeoutInterval = 8
            if let (aData, _) = try? await URLSession.shared.data(for: aReq),
               let aHTML = String(data: aData, encoding: .utf8) {
                dmgURL = Self.extractDmgURLFromHTML(aHTML, tag: tag)
            }
        }

        return (tag, notes, dmgURL, finalURL)
    }

    nonisolated private static func extractReleaseBodyFromHTML(_ html: String) -> String {
        guard let markerRange = html.range(of: #"class="markdown-body"#, options: .literal),
              let openBracket = html[markerRange.upperBound...].firstIndex(of: ">") else {
            return ""
        }
        let contentStart = html.index(after: openBracket)
        let sub = html[contentStart...]
        guard let endDiv = sub.range(of: "</div>") else { return "" }
        var body = String(sub[..<endDiv.lowerBound])
        body = body.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
        body = body.replacingOccurrences(of: #"</p>|</li>|</h[1-6]>"#, with: "\n", options: .regularExpression)
        body = body.replacingOccurrences(of: #"<li[^>]*>"#, with: "• ", options: .regularExpression)
        body = body.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "]
        for (k, v) in entities { body = body.replacingOccurrences(of: k, with: v) }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func extractDmgURLFromHTML(_ html: String, tag: String) -> URL? {
        #if arch(arm64)
        let preferred = "arm64"
        #else
        let preferred = "x86_64"
        #endif
        let pattern = #"href="(/[^"]+/releases/download/[^"]+\.dmg)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = regex.matches(in: html, range: nsRange)

        var archURL: URL?; var univURL: URL?; var anyDmg: URL?
        for m in matches {
            guard m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: html) else { continue }
            let relPath = String(html[r])
            var c = URLComponents(); c.scheme = "https"; c.host = "github.com"; c.path = relPath
            guard let u = c.url else { continue }
            let low = relPath.lowercased()
            if low.contains(preferred) { archURL = u }
            else if low.contains("universal") { univURL = u }
            else { anyDmg = u }
        }
        return archURL ?? univURL ?? anyDmg
    }

    private static func formatReleaseNotes(_ raw: String) -> String {
        let lines = raw.components(separatedBy: .newlines)
        var cleaned = [String]()
        for line in lines {
            var s = line.trimmingCharacters(in: .whitespaces)
            if s == "---" || s == "***" || s.hasPrefix("```") { continue }
            while s.hasPrefix("#") { s.removeFirst() }
            s = s.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("* ") || s.hasPrefix("- ") {
                s = "• " + s.dropFirst(2)
            }
            s = s.replacingOccurrences(of: "**", with: "")
            s = s.replacingOccurrences(of: "`", with: "")
            cleaned.append(s)
        }
        return cleaned.joined(separator: "\n")
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func presentUpdateDialog(version: String, notes: String, downloadURL: URL, pageURL: URL) {
        let alert = NSAlert()
        alert.messageText = String(
            format: NSLocalizedString("updater.available_title", value: "Доступна версия About This Mac %@", comment: ""),
            version
        )
        alert.informativeText = String(
            format: NSLocalizedString("updater.current_version", value: "Вы используете версию %@.", comment: ""),
            currentVersion
        )

        if !notes.isEmpty {
            let formatted = Self.formatReleaseNotes(notes)
            let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 220))
            scrollView.hasVerticalScroller = true
            scrollView.borderType = .bezelBorder
            scrollView.drawsBackground = true

            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 220))
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 8, height: 8)
            textView.font = NSFont.systemFont(ofSize: 12.5)
            textView.textColor = NSColor.labelColor
            textView.string = formatted

            scrollView.documentView = textView
            alert.accessoryView = scrollView
        }

        let isDirectDmg = downloadURL.pathExtension.lowercased() == "dmg"
        alert.addButton(withTitle: isDirectDmg
            ? NSLocalizedString("updater.download_btn", value: "Загрузить обновление", comment: "")
            : NSLocalizedString("updater.open_page_btn", value: "Открыть страницу релиза", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("updater.later_btn", value: "Позже", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("updater.skip_btn", value: "Пропустить эту версию", comment: ""))

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(downloadURL)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(version, forKey: skippedVersionKey)
        default:
            break
        }
    }

    nonisolated private static func pickAsset(from assets: [[String: Any]]) -> URL? {
        #if arch(arm64)
        let preferred = "arm64"
        #else
        let preferred = "x86_64"
        #endif
        var archURL: URL?; var univURL: URL?; var anyDmg: URL?
        for a in assets {
            guard let name = a["name"] as? String, let s = a["browser_download_url"] as? String, let u = URL(string: s) else { continue }
            let low = name.lowercased()
            guard low.hasSuffix(".dmg") else { continue }
            if low.contains(preferred) { archURL = u }
            else if low.contains("universal") { univURL = u }
            else { anyDmg = u }
        }
        return archURL ?? univURL ?? anyDmg
    }

    nonisolated private static func normalize(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let noV = (t.hasPrefix("v") || t.hasPrefix("V")) ? String(t.dropFirst()) : t
        return noV.split(separator: " ").first.map(String.init) ?? noV
    }

    nonisolated private static func isVersion(_ aStr: String, newerThan bStr: String) -> Bool {
        let a = aStr.split(separator: ".").compactMap { Int($0) }; let b = bStr.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let av = i < a.count ? a[i] : 0; let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
