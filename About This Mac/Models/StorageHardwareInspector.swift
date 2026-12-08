//
//  StorageHardwareInspector.swift
//  About This Mac
//
//  Created by iTGemini on 08.12.2026.
//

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
}
// MARK: - EFI Partition Management

struct EFIPartitionInfo: Sendable {
    let bsdName: String      // Например, "disk0s1"
    let mountPoint: String?  // Например, "/Volumes/EFI" или nil, если не примонтирован
    var isMounted: Bool { mountPoint != nil && !(mountPoint?.isEmpty ?? true) }
}

extension StorageHardwareInspector {
    
    /// Finds the EFI partition on the same physical disk where the specified volume is located
    static func findEFIPartition(forMountPoint mountPoint: String) -> EFIPartitionInfo? {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, URL(fileURLWithPath: mountPoint) as CFURL),
              let bsdPtr = DADiskGetBSDName(disk) else {
            return nil
        }
        
        let volumeBSD = String(cString: bsdPtr)
        guard let physicalDisk = resolvePhysicalWholeDisk(for: volumeBSD),
              let listData = runDiskutil(["list", "-plist", physicalDisk]),
              let plist = try? PropertyListSerialization.propertyList(from: listData, format: nil) as? [String: Any],
              let disksAndPartitions = plist["AllDisksAndPartitions"] as? [[String: Any]] else {
            return nil
        }
        
        for diskEntry in disksAndPartitions {
            guard let partitions = diskEntry["Partitions"] as? [[String: Any]] else { continue }
            for part in partitions {
                let content = (part["Content"] as? String) ?? ""
                if content == "EFI", let efiBSD = part["DeviceIdentifier"] as? String {
                    let currentMount = getMountPoint(forBSDName: efiBSD)
                    return EFIPartitionInfo(bsdName: efiBSD, mountPoint: currentMount)
                }
            }
        }
        
        return nil
    }
    
    /// Mounts the EFI partition via a system password / Touch ID prompt
    static func mountEFI(bsdName: String) async throws {
        guard bsdName.range(of: #"^disk\d+s\d+$"#, options: .regularExpression) != nil else {
            throw NSError(domain: "EFIError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid BSD identifier"])
        }
        
        try await Task.detached(priority: .userInitiated) {
            let scriptSource = "do shell script \"/usr/sbin/diskutil mount \(bsdName)\" with administrator privileges"
            var errorDict: NSDictionary?
            guard let script = NSAppleScript(source: scriptSource) else {
                throw NSError(domain: "EFIError", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize AppleScript"])
            }
            
            let result = script.executeAndReturnError(&errorDict)
            if result.descriptorType == 0, let err = errorDict {
                if let errNum = err[NSAppleScript.errorNumber] as? Int, errNum == -128 {
                    throw CancellationError()
                }
                let message = (err[NSAppleScript.errorMessage] as? String) ?? "Failed to mount EFI"
                throw NSError(domain: "EFIError", code: 3, userInfo: [NSLocalizedDescriptionKey: message])
            }
        }.value
    }
    
    /// Unmounts the EFI partition without prompting for a password
    static func unmountEFI(bsdName: String) async throws {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
            process.arguments = ["unmount", bsdName]
            
            let errPipe = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errPipe
            
            try process.run()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            
            if process.terminationStatus != 0 {
                let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Failed to unmount EFI"
                throw NSError(domain: "EFIError", code: 4, userInfo: [NSLocalizedDescriptionKey: errMsg])
            }
        }.value
    }
    
    // MARK: - Private EFI Helpers
    
    private static func resolvePhysicalWholeDisk(for bsdName: String) -> String? {
        guard let data = runDiskutil(["info", "-plist", bsdName]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        if let stores = plist["APFSPhysicalStores"] as? [[String: Any]],
           let store = stores.first?["APFSPhysicalStore"] as? String,
           let range = store.range(of: #"^disk\d+"#, options: .regularExpression) {
            return String(store[range])
        }
        if let parent = plist["ParentWholeDisk"] as? String {
            return parent
        }
        if let range = bsdName.range(of: #"^disk\d+"#, options: .regularExpression) {
            return String(bsdName[range])
        }
        return nil
    }
    
    private static func getMountPoint(forBSDName bsdName: String) -> String? {
        guard let data = runDiskutil(["info", "-plist", bsdName]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let mount = plist["MountPoint"] as? String, !mount.isEmpty else {
            return nil
        }
        return mount
    }
    
    private static func runDiskutil(_ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }
}


