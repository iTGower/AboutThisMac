import Foundation
import AppKit
import IOKit
import IOKit.storage
import DiskArbitration

struct StorageDetailItem: Identifiable, Hashable {
    let id = UUID()
    let key: String
    let value: String
}

struct StorageHardwareDetails: Sendable {
    let hardwareItems: [StorageDetailItem]
    let smartItems: [StorageDetailItem]
}

struct OpticalDriveItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let interconnect: String
    let firmware: String?
    let cache: String?
    let readCapabilities: String?
    let writeCapabilities: String?
    let mediaInserted: String?
}

struct ThunderboltDeviceItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let vendor: String?
    let deviceID: String?
    let speed: String?
    let firmware: String?
}

struct ThunderboltBusItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let speed: String?
    let firmwareVersion: String?
    let connectedDevices: [ThunderboltDeviceItem]
}

struct FolderSizeItem: Identifiable, Sendable {
    let id: String
    let name: String
    let bytes: Double
}

struct EFIPartitionInfo: Equatable, Sendable {
    let bsdName: String
    let mountPoint: String?
    let openCoreVersion: String?
    let configPlistPath: String?
    var isMounted: Bool { mountPoint != nil }
}

enum StorageHardwareInspector {
    
    static func ejectVolume(at mountPoint: String) async throws {
        let url = URL(fileURLWithPath: mountPoint)
        try await Task.detached(priority: .userInitiated) {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
        }.value
    }
    
    static func isEjectable(mountPoint: String) -> Bool {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return false }
        let url = URL(fileURLWithPath: mountPoint) as CFURL
        guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url),
              let desc = DADiskCopyDescription(disk) as? [String: Any] else {
            return false
        }
        
        if let ejectable = desc[kDADiskDescriptionMediaEjectableKey as String] as? Bool, ejectable {
            return true
        }
        
        if let isInternal = desc[kDADiskDescriptionDeviceInternalKey as String] as? Bool, !isInternal {
            return true
        }
        
        return false
    }
    
    static func inspect(mountPoint: String) -> StorageHardwareDetails {
        var hwItems: [StorageDetailItem] = []
        var smartItems: [StorageDetailItem] = []
        
        guard let session = DASessionCreate(kCFAllocatorDefault) else {
            return StorageHardwareDetails(hardwareItems: [], smartItems: [])
        }
        
        let url = URL(fileURLWithPath: mountPoint) as CFURL
        guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url) else {
            return StorageHardwareDetails(hardwareItems: [], smartItems: [])
        }
        
        var bsdName: String?
        if let bsdNamePtr = DADiskGetBSDName(disk) {
            let name = String(cString: bsdNamePtr)
            bsdName = name
            hwItems.append(StorageDetailItem(key: "BSD Name", value: name))
        }
        
        let media = DADiskCopyIOMedia(disk)
        guard media != 0 else {
            return StorageHardwareDetails(hardwareItems: hwItems, smartItems: [])
        }
        defer { IOObjectRelease(media) }
        
        let treeInfo = walkIOKitStorageTree(from: media)
        
        if let model = treeInfo.deviceModel {
            hwItems.append(StorageDetailItem(key: "Device Model", value: model))
        }
        if let vendor = treeInfo.vendorName {
            hwItems.append(StorageDetailItem(key: "Vendor", value: vendor))
        }
        if let busInfo = treeInfo.busSpeedInfo {
            hwItems.append(StorageDetailItem(key: "Bus Speed", value: busInfo))
        }
        if let firmware = treeInfo.firmwareRevision {
            hwItems.append(StorageDetailItem(key: "Firmware", value: firmware))
        }
        if let serial = treeInfo.serialNumber {
            hwItems.append(StorageDetailItem(key: "Serial Number", value: serial))
        }
        if let trim = treeInfo.trimSupport {
            hwItems.append(StorageDetailItem(key: "TRIM Support", value: trim))
        }
        if let blockSize = treeInfo.physicalBlockSize {
            hwItems.append(StorageDetailItem(key: "Block Size", value: blockSize))
        }
        
        if let bsd = bsdName {
            let diskutilInfo = readDiskutilPhysicalInfo(bsdName: bsd)
            hwItems.append(contentsOf: diskutilInfo.hw)
            smartItems.append(contentsOf: diskutilInfo.smart)
        }
        
        if smartItems.isEmpty, let fallbackStatus = treeInfo.smartStatus {
            smartItems.append(StorageDetailItem(key: "SMART Status", value: fallbackStatus))
        }
        
        if let model = treeInfo.deviceModel, !model.isEmpty {
            let nvmeExtra = readNVMeProfilerDetails(forModel: model, existingHW: hwItems, existingSMART: smartItems)
            hwItems.append(contentsOf: nvmeExtra.hw)
            smartItems.append(contentsOf: nvmeExtra.smart)
        }
        
        return StorageHardwareDetails(hardwareItems: hwItems, smartItems: smartItems)
    }

    private struct StorageTreeData {
        var deviceModel: String?
        var vendorName: String?
        var firmwareRevision: String?
        var serialNumber: String?
        var busSpeedInfo: String?
        var trimSupport: String?
        var physicalBlockSize: String?
        var smartStatus: String?
    }
    private static func walkIOKitStorageTree(from media: io_registry_entry_t) -> StorageTreeData {
        var data = StorageTreeData()
        var current: io_registry_entry_t = media
        IOObjectRetain(current)
        
        while current != 0 {
            var propsRef: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(current, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let props = propsRef?.takeRetainedValue() as? [String: Any] {
                
                if data.physicalBlockSize == nil, let blockSize = props["Preferred Block Size"] as? Int, blockSize > 0 {
                    data.physicalBlockSize = "\(blockSize) Bytes"
                }
                
                if let devChars = props["Device Characteristics"] as? [String: Any] {
                    if data.deviceModel == nil, let prod = devChars["Product Name"] as? String {
                        let clean = prod.trimmingCharacters(in: .whitespaces)
                        if !clean.isEmpty { data.deviceModel = clean }
                    }
                    if data.vendorName == nil, let vend = devChars["Vendor Name"] as? String {
                        let clean = vend.trimmingCharacters(in: .whitespaces)
                        if !clean.isEmpty { data.vendorName = clean }
                    }
                    if data.firmwareRevision == nil, let rev = devChars["Product Revision Level"] as? String {
                        let clean = rev.trimmingCharacters(in: .whitespaces)
                        if !clean.isEmpty && clean != "0" { data.firmwareRevision = clean }
                    }
                    if data.serialNumber == nil, let ser = devChars["Serial Number"] as? String {
                        let clean = ser.trimmingCharacters(in: .whitespaces)
                        if !clean.isEmpty { data.serialNumber = clean }
                    }
                }
                
                if let protoChars = props["Protocol Characteristics"] as? [String: Any] {
                    if data.trimSupport == nil, let trim = protoChars["TRIM Supported"] as? Bool {
                        data.trimSupport = trim ? "Yes" : "No"
                    }
                    if data.busSpeedInfo == nil,
                       let speed = protoChars["Link Speed"] as? String,
                       let width = protoChars["Link Width"] as? String {
                        data.busSpeedInfo = "\(speed) (\(width))"
                    } else if data.busSpeedInfo == nil, let speed = protoChars["Link Speed"] as? String {
                        data.busSpeedInfo = speed
                    }
                }
                
                if data.smartStatus == nil, let status = props["SMART Status"] as? String {
                    data.smartStatus = status
                }
                
                if data.busSpeedInfo == nil, let usbSpeed = props["Device Speed"] as? Int {
                    data.busSpeedInfo = formatUSBSpeed(usbSpeed)
                }
                if data.deviceModel == nil, let usbName = props["USB Product Name"] as? String {
                    let clean = usbName.trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty { data.deviceModel = clean }
                }
                if data.serialNumber == nil, let usbSerial = props["USB Serial Number"] as? String {
                    let clean = usbSerial.trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty { data.serialNumber = clean }
                }
            }
            
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            if status != KERN_SUCCESS { break }
            current = parent
        }
        
        if data.vendorName == nil, let model = data.deviceModel, model.uppercased().hasPrefix("APPLE") {
            data.vendorName = "Apple"
        }
        
        return data
    }
    
    private static func formatUSBSpeed(_ code: Int) -> String {
        switch code {
        case 0: return "USB 1.0 (1.5 Mbps)"
        case 1: return "USB 1.1 (12 Mbps)"
        case 2: return "USB 2.0 (480 Mbps)"
        case 3: return "USB 3.0 / 3.2 Gen 1 (5 Gbps)"
        case 4: return "USB 3.1 / 3.2 Gen 2 (10 Gbps)"
        case 5: return "USB 3.2 Gen 2x2 (20 Gbps)"
        case 6: return "USB4 / Thunderbolt (40 Gbps)"
        default: return "USB"
        }
    }
    
    // MARK: - Sandbox-Safe SMART & NVMe Bus Reader
    
    private static func readDiskutilPhysicalInfo(bsdName: String) -> (hw: [StorageDetailItem], smart: [StorageDetailItem]) {
        var hw: [StorageDetailItem] = []
        var smart: [StorageDetailItem] = []
        
        let physicalDisk: String = {
            if let range = bsdName.range(of: #"^disk\d+"#, options: .regularExpression) {
                return String(bsdName[range])
            }
            return bsdName
        }()
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", physicalDisk]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            
            guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return (hw, smart)
            }
            
            if let smartStatus = plist["SMARTStatus"] as? String, !smartStatus.isEmpty, smartStatus != "Not Supported" {
                smart.append(StorageDetailItem(key: "SMART Status", value: smartStatus))
            }
            if let isSSD = plist["SolidState"] as? Bool {
                hw.append(StorageDetailItem(
                    key: "Medium Type",
                    value: isSSD ? "SSD (Solid State)" : "HDD"
                ))
            }
            if let isInternal = plist["Internal"] as? Bool {
                let valKey = isInternal ? "display.val.built_in" : "display.val.external"
                hw.append(StorageDetailItem(
                    key: "Location",
                    value: NSLocalizedString(valKey, comment: "")
                ))
            }
        } catch {
        }
        return (hw, smart)
    }
    
    private static func readNVMeProfilerDetails(
        forModel model: String,
        existingHW: [StorageDetailItem],
        existingSMART: [StorageDetailItem]
    ) -> (hw: [StorageDetailItem], smart: [StorageDetailItem]) {
        var hw: [StorageDetailItem] = []
        var smart: [StorageDetailItem] = []
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPNVMeDataType", "-json"]
        process.environment = ["LC_ALL": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let controllers = root["SPNVMeDataType"] as? [[String: Any]] else {
                return (hw, smart)
            }
            for ctrl in controllers {
                let items = ctrl["_items"] as? [[String: Any]] ?? []
                for dev in items {
                    let devModel = (dev["device_model"] as? String) ?? ""
                    guard devModel.localizedCaseInsensitiveContains(model) || model.localizedCaseInsensitiveContains(devModel) else {
                        continue
                    }
                    if !existingHW.contains(where: { $0.key == "TRIM Support" }),
                       let trim = dev["spnvme_trim_support"] as? String {
                        hw.append(StorageDetailItem(key: "TRIM Support", value: trim))
                    }
                    if !existingHW.contains(where: { $0.key == "Bus Speed" }) {
                        let speed = dev["spnvme_linkspeed"] as? String
                        let width = dev["spnvme_linkwidth"] as? String
                        if let s = speed, let w = width {
                            hw.append(StorageDetailItem(key: "Bus Speed", value: "\(s) (\(w))"))
                        } else if let s = speed {
                            hw.append(StorageDetailItem(key: "Bus Speed", value: s))
                        }
                    }
                    if existingSMART.isEmpty, let status = dev["smart_status"] as? String {
                        smart.append(StorageDetailItem(key: "SMART Status", value: status))
                    }
                }
            }
        } catch {
        }
        return (hw, smart)
    }

    private nonisolated(unsafe) static var cachedBusInfo: (timestamp: Date, optical: [OpticalDriveItem], tb: [ThunderboltBusItem])?
    static func invalidateBusCache() { cachedBusInfo = nil }

    static func collectOpticalAndThunderbolt() -> (optical: [OpticalDriveItem], tb: [ThunderboltBusItem]) {
        if let c = cachedBusInfo, Date().timeIntervalSince(c.timestamp) < 15 { return (c.optical, c.tb) }
        let opt = parseOpticalDrives()
        let tb = parseThunderboltBuses()
        cachedBusInfo = (Date(), opt, tb)
        return (opt, tb)
    }

    static func ejectOpticalTray() async {
        await Task.detached(priority: .userInitiated) { _ = runShell("/usr/bin/drutil tray eject 2>/dev/null") }.value
    }

    static func efiPartition(forMountPoint mountPoint: String) -> EFIPartitionInfo? {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, URL(fileURLWithPath: mountPoint) as CFURL),
              let bsdPtr = DADiskGetBSDName(disk) else { return nil }
        var whole = String(cString: bsdPtr).replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
        if let info = diskutilInfo(whole), let stores = info["APFSPhysicalStores"] as? [[String: Any]],
           let first = stores.first?["APFSPhysicalStore"] as? String {
            whole = first.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
        }
        let efiBSD = "\(whole)s1"
        guard let efiInfo = diskutilInfo(efiBSD), (efiInfo["Content"] as? String) == "EFI" else { return nil }
        let mounted = (efiInfo["MountPoint"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        var ocVer: String?; var cfgPath: String?
        if let mp = mounted {
            let ocDir = URL(fileURLWithPath: mp).appendingPathComponent("EFI/OC")
            let cfg = ocDir.appendingPathComponent("config.plist")
            if FileManager.default.fileExists(atPath: cfg.path) { cfgPath = cfg.path }
            if let data = try? Data(contentsOf: ocDir.appendingPathComponent("OpenCore.efi"), options: .mappedIfSafe),
               let text = String(data: data, encoding: .isoLatin1),
               let r = text.range(of: #"REL-\d{3}-\d{4}-\d{2}-\d{2}|DBG-\d{3}-\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
                let parts = String(text[r]).split(separator: "-")
                if parts.count >= 2, parts[1].count == 3 {
                    let d = Array(parts[1]); ocVer = "OpenCore \(d[0]).\(d[1]).\(d[2]) (\(parts[0]))"
                } else { ocVer = String(text[r]) }
            }
        }
        return EFIPartitionInfo(bsdName: efiBSD, mountPoint: mounted, openCoreVersion: ocVer, configPlistPath: cfgPath)
    }

    static func toggleEFI(bsdName: String, mount: Bool) async throws {
        try await Task.detached(priority: .userInitiated) {
            let act = mount ? "mount" : "unmount"
            let script = "do shell script \"/usr/sbin/diskutil \(act) /dev/\(bsdName)\" with administrator privileges"
            let p = Process(); let err = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]
            p.standardOutput = FileHandle.nullDevice; p.standardError = err
            try p.run(); let d = err.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            if p.terminationStatus != 0 {
                throw NSError(domain: "Storage", code: Int(p.terminationStatus), userInfo: [NSLocalizedDescriptionKey: String(data: d, encoding: .utf8) ?? "Error"])
            }
        }.value
    }

    static func topLargestFolders(atMountPoint mountPoint: String) -> [FolderSizeItem] {
        let path = (mountPoint == "/") ? FileManager.default.homeDirectoryForCurrentUser.path : mountPoint
        guard let kids = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { return [] }
        let skip: Set<String> = ["Library", "System", "Volumes", "private", "dev", "cores", ".Spotlight-V100", ".Trashes"]
        var res: [FolderSizeItem] = []
        for c in kids where !(mountPoint == "/" && skip.contains(c.lastPathComponent)) {
            guard let v = try? c.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), v.isDirectory == true, v.isSymbolicLink != true else { continue }
            let out = runShell("/usr/bin/du -sk \"\(c.path)\" 2>/dev/null")
            if let kb = out.split(whereSeparator: \.isWhitespace).first.flatMap({ Double($0) }), kb > 1024 {
                res.append(FolderSizeItem(id: c.path, name: c.lastPathComponent, bytes: kb * 1024))
            }
        }
        return Array(res.sorted { $0.bytes > $1.bytes }.prefix(5))
    }

    private static func parseOpticalDrives() -> [OpticalDriveItem] {
        guard let root = profilerJSON("SPDiscBurningDataType"), let items = root["SPDiscBurningDataType"] as? [[String: Any]] else { return [] }
        return items.enumerated().map { i, d in
            let w = [d["device_cdwrite"], d["device_dvdwrite"], d["device_bdwrite"]].compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "-" }.joined(separator: ", ")
            let r = [d["device_cdread"], d["device_dvdread"], d["device_bdread"]].compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "-" }.joined(separator: ", ")
            var media: String?
            if let first = (d["device_media"] as? [[String: Any]])?.first, let t = (first["media_type"] as? String) ?? (first["_name"] as? String), !t.isEmpty {
                media = (first["media_blank"] as? String) == "spdisc_yes" ? "\(t) (Blank)" : t
            }
            return OpticalDriveItem(id: "opt-\(i)", name: (d["_name"] as? String) ?? "Optical Drive", interconnect: (d["device_interconnect"] as? String) ?? "—", firmware: d["device_firmware"] as? String, cache: d["device_cache"] as? String, readCapabilities: r.isEmpty ? nil : r, writeCapabilities: w.isEmpty ? nil : w, mediaInserted: media)
        }
    }

    private static func parseThunderboltBuses() -> [ThunderboltBusItem] {
        guard let root = profilerJSON("SPThunderboltDataType"), let items = root["SPThunderboltDataType"] as? [[String: Any]] else { return [] }
        return items.enumerated().map { i, b in
            let raw = (b["_name"] as? String) ?? "Thunderbolt Bus"
            let name = raw.replacingOccurrences(of: "thunderboltusb4_bus_", with: "Thunderbolt / USB4 · Bus ").replacingOccurrences(of: "thunderbolt_bus_", with: "Thunderbolt · Bus ")
            let speed = (b["receptacle_1_tag"] as? [String: Any])?["current_speed_key"] as? String ?? (b["current_speed_key"] as? String)
            let devs = ((b["_items"] as? [[String: Any]]) ?? []).enumerated().map { j, c in
                ThunderboltDeviceItem(id: "tb-\(i)-\(j)", name: (c["_name"] as? String) ?? "Thunderbolt Device", vendor: c["vendor_name_key"] as? String, deviceID: c["device_id_key"] as? String, speed: c["current_speed_key"] as? String, firmware: c["firmware_version_key"] as? String)
            }
            return ThunderboltBusItem(id: "tb-\(i)", name: name, speed: speed, firmwareVersion: b["firmware_version_key"] as? String, connectedDevices: devs)
        }
    }

    private static func diskutilInfo(_ target: String) -> [String: Any]? {
        guard let data = runShell("/usr/sbin/diskutil info -plist \"\(target)\" 2>/dev/null").data(using: .utf8) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func profilerJSON(_ dataType: String) -> [String: Any]? {
        guard let data = runShell("/usr/sbin/system_profiler \(dataType) -json 2>/dev/null").data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func runShell(_ cmd: String) -> String {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = ["-c", cmd]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(data: d, encoding: .utf8) ?? ""
    }
}
