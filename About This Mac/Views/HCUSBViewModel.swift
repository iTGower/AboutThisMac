//
//  HCUSBViewModel.swift
//  About This Mac
//
//  Created by iTGemini on 22.12.2026.
//

import Combine
import Foundation
import IOKit
import IOKit.usb
import AppKit

struct USBControllerItem: Identifiable, Sendable {
    let id: String
    let name: String
    let driver: String
    let pciDeviceID: String
    let pciVendorID: String
    let busNumber: String
}

struct USBDeviceItem: Identifiable, Sendable {
    let id: String
    let name: String
    let manufacturer: String
    let vendorID: String
    let productID: String
    let serialNumber: String
    let speed: String
    let locationID: String
    let bcdDevice: String
    let currentRequired: String
    let currentAvailable: String
    let extraCurrent: String
    let busName: String
    let mountPath: String?
    let volumeName: String?
    let isHub: Bool
    let usbPortPath: String?
    let usbConnectorType: Int?

    var systemIconName: String {
        let lower = (name + " " + manufacturer).lowercased()
        if lower.contains("ipad") { return "ipad" }
        if lower.contains("iphone") { return "iphone" }
        if lower.contains("watch") { return "applewatch" }
        if lower.contains("airpods") { return "airpodspro" }
        if mountPath != nil || lower.contains("storage") || lower.contains("ssd") || lower.contains("flash") || lower.contains("disk") || lower.contains("card reader") || lower.contains("nvme") || lower.contains("jmicron") || lower.contains("realtek rtl92") || lower.contains("asmedia") {
            return "externaldrive.connected.to.line.below"
        }
        if lower.contains("earphone") || lower.contains("headphone") || lower.contains("headset") || lower.contains("earbud") { return "headphones" }
        if lower.contains("speaker") || lower.contains("audio system") || lower.contains("soundbar") { return "hifispeaker" }
        if lower.contains("audio") || lower.contains("dac") || lower.contains("microphone") || lower.contains("mic ") || lower.contains("sound") || lower.contains("ktmicro") { return "speaker.wave.2" }
        let vpLower = vendorProductDisplay.lowercased()
        if lower.contains("bluetooth") || vpLower.hasPrefix("0a5c:") || vpLower.hasPrefix("8087:") || vpLower.hasPrefix("05ac:82") {
            return "dot.radiowaves.left.and.right"
        }
        if lower.contains("camera") || lower.contains("webcam") || lower.contains("video") || vpLower.hasPrefix("046d:08") {
            return "web.camera"
        }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("mouse") || lower.contains("trackpad") || lower.contains("a4tech") { return "computermouse" }
        if isHub || lower.contains("hub") || lower.contains("dock") { return "point.3.connected.trianglepath.dotted" }
        return "cable.connector"
    }

    var vendorProductDisplay: String {
        let v = vendorID.isEmpty ? "—" : formatCleanHexIDs(vendorID)
        let p = productID.isEmpty ? "—" : formatCleanHexIDs(productID)
        return "\(v):\(p)"
    }
}

@MainActor
final class USBViewModel: ObservableObject {
    @Published private(set) var controllers: [USBControllerItem] = []
    @Published private(set) var devices: [USBDeviceItem] = []
    @Published private(set) var isLoading: Bool = false
    @Published var statusMessage: String? = nil

    private var notifyPort: IONotificationPortRef?
    private var addedIter: io_iterator_t = 0
    private var removedIter: io_iterator_t = 0
    private var debounceTask: Task<Void, Never>?

    init() {
        setupHotplugMonitoring()
        refresh()
    }

    isolated deinit {
        if addedIter != 0 { IOObjectRelease(addedIter) }
        if removedIter != 0 { IOObjectRelease(removedIter) }
        if let port = notifyPort { IONotificationPortDestroy(port) }
    }

    func refresh() {
        isLoading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { Self.fetchUSBTopology() }.value
            self.controllers = result.controllers
            self.devices = result.devices
            self.isLoading = false
        }
    }

    func ejectVolume(at path: String) {
        let url = URL(fileURLWithPath: path)
        Task.detached(priority: .userInitiated) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                await MainActor.run {
                    self.statusMessage = NSLocalizedString("usb.ejected", value: "Устройство безопасно извлечено", comment: "")
                    self.refresh()
                }
            } catch {
                await MainActor.run { self.statusMessage = error.localizedDescription }
            }
        }
    }

    private func scheduleDebouncedRefresh() {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled else { return }
            self.refresh()
        }
    }

    private func setupHotplugMonitoring() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            while case let item = IOIteratorNext(iterator), item != 0 { IOObjectRelease(item) }
            guard let refcon else { return }
            let vm = Unmanaged<USBViewModel>.fromOpaque(refcon).takeUnretainedValue()
            Task { @MainActor in vm.scheduleDebouncedRefresh() }
        }
        for serviceName in ["IOUSBHostDevice", "IOUSBDevice"] {
            if let matchAdd = IOServiceMatching(serviceName) {
                var iter: io_iterator_t = 0
                IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matchAdd, callback, selfPtr, &iter)
                while case let item = IOIteratorNext(iter), item != 0 { IOObjectRelease(item) }
                if addedIter == 0 { addedIter = iter }
            }
            if let matchRem = IOServiceMatching(serviceName) {
                var iter: io_iterator_t = 0
                IOServiceAddMatchingNotification(port, kIOTerminatedNotification, matchRem, callback, selfPtr, &iter)
                while case let item = IOIteratorNext(iter), item != 0 { IOObjectRelease(item) }
                if removedIter == 0 { removedIter = iter }
            }
        }
    }

    nonisolated private static func resolveUSBPortInfo(for deviceEntry: io_registry_entry_t) -> (portPath: String, connectorType: Int?)? {
        var currentEntry = deviceEntry
        IOObjectRetain(currentEntry)
        defer { IOObjectRelease(currentEntry) }
        var portName: String? = nil
        var controllerName: String? = nil
        var connectorType: Int? = nil

        for _ in 0..<12 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(currentEntry, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0 else { break }
            IOObjectRelease(currentEntry)
            currentEntry = parent
            var nameBuf = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(currentEntry, &nameBuf)
            let cleanName = String(decoding: nameBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).components(separatedBy: "@").first ?? ""

            if portName == nil && (cleanName.hasPrefix("HS") || cleanName.hasPrefix("SS") || cleanName.hasPrefix("PRT") || cleanName.hasPrefix("usb-drd") || cleanName.contains("-port-")) {
                portName = cleanName
                if let val = IORegistryEntryCreateCFProperty(currentEntry, "UsbConnector" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int {
                    connectorType = val
                } else if let data = IORegistryEntryCreateCFProperty(currentEntry, "UsbConnector" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data, let first = data.first {
                    connectorType = Int(first)
                }
            }
            if controllerName == nil && (cleanName.hasPrefix("XHC") || cleanName.hasPrefix("EHC") || cleanName.hasPrefix("AS43") || cleanName.hasPrefix("AppleT81")) {
                controllerName = cleanName
                if portName != nil { break }
            }
        }
        if let ctrl = controllerName, let port = portName, ctrl != port { return ("\(ctrl): \(port)", connectorType) }
        if let port = portName { return (port, connectorType) }
        return nil
    }

    nonisolated private static func fetchUSBTopology() -> (controllers: [USBControllerItem], devices: [USBDeviceItem]) {
        var ctrls: [USBControllerItem] = []
        var seenCtrl = Set<String>()
        for cls in ["AppleUSBHostController", "AppleUSBXHCIPCI", "AppleUSBXHCI", "AppleUSBEHCI", "IOUSBController"] {
            guard let m = IOServiceMatching(cls) else { continue }
            var iter: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, m, &iter) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iter) }
            while case let svc = IOIteratorNext(iter), svc != 0 {
                defer { IOObjectRelease(svc) }
                var buf = [CChar](repeating: 0, count: 128)
                IORegistryEntryGetName(svc, &buf)
                let entryName = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let props = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
                let busNum = (props["USBBusNumber"] as? NSNumber)?.intValue ?? (props["locationID"] as? NSNumber).map { Int($0.uint32Value >> 24) }
                let busStr = busNum.map { String(format: "%02X", $0) } ?? ""
                let key = "\(entryName)_\(busStr)"
                if seenCtrl.contains(key) { continue }
                seenCtrl.insert(key)
                var pciVen = "", pciDev = "", parent: io_registry_entry_t = 0
                if IORegistryEntryGetParentEntry(svc, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0 {
                    defer { IOObjectRelease(parent) }
                    if let v = IORegistryEntryCreateCFProperty(parent, "vendor-id" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data, v.count >= 2 {
                        pciVen = String(format: "%04X", UInt16(v[0]) | (UInt16(v[1]) << 8))
                    }
                    if let d = IORegistryEntryCreateCFProperty(parent, "device-id" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data, d.count >= 2 {
                        pciDev = String(format: "%04X", UInt16(d[0]) | (UInt16(d[1]) << 8))
                    }
                    if let r = IORegistryEntryCreateCFProperty(parent, "revision-id" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data, let rev = r.first, !pciDev.isEmpty {
                        pciDev += String(format: " (rev %02X)", rev)
                    }
                }
                ctrls.append(USBControllerItem(id: key, name: entryName, driver: props["IOClass"] as? String ?? entryName, pciDeviceID: pciDev, pciVendorID: pciVen, busNumber: busStr))
            }
        }

        var devs: [USBDeviceItem] = []
        var seenDev = Set<String>()
        let speeds = [0: "1.5 Mb/s (Low Speed)", 1: "12 Mb/s (Full Speed)", 2: "480 Mb/s (High Speed)", 3: "5 Gb/s (SuperSpeed)", 4: "10 Gb/s (SuperSpeed+)", 5: "20 Gb/s (SuperSpeed+ 20Gb)"]
        var vols: [(String, String)] = []
        if let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey], options: [.skipHiddenVolumes]) {
            for u in urls {
                if let v = try? u.resourceValues(forKeys: [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey]), (v.volumeIsEjectable == true || v.volumeIsRemovable == true) {
                    vols.append((v.volumeName ?? u.lastPathComponent, u.path))
                }
            }
        }

        for cls in ["IOUSBHostDevice", "IOUSBDevice"] {
            guard let m = IOServiceMatching(cls) else { continue }
            var iter: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, m, &iter) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iter) }
            while case let svc = IOIteratorNext(iter), svc != 0 {
                defer { IOObjectRelease(svc) }
                var buf = [CChar](repeating: 0, count: 128)
                IORegistryEntryGetName(svc, &buf)
                let fallback = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if fallback.lowercased().contains("root hub") { continue }
                var propsRef: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let props = propsRef?.takeRetainedValue() as? [String: Any] else { continue }

                let prod = (props["USB Product Name"] as? String ?? props["kUSBProductString"] as? String ?? fallback).trimmingCharacters(in: .whitespacesAndNewlines)
                let vend = (props["USB Vendor Name"] as? String ?? props["kUSBVendorString"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let serial = (props["USB Serial Number"] as? String ?? props["kUSBSerialNumberString"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let idV = (props["idVendor"] as? NSNumber)?.uint16Value ?? 0
                let idP = (props["idProduct"] as? NSNumber)?.uint16Value ?? 0
                let loc = (props["locationID"] as? NSNumber)?.uint32Value ?? 0
                let bcd = (props["bcdDevice"] as? NSNumber)?.uint16Value ?? 0
                let vHex = idV > 0 ? String(format: "%04X", idV) : ""
                let pHex = idP > 0 ? String(format: "%04X", idP) : ""
                let lHex = loc > 0 ? String(format: "%08X", loc) : ""
                let key = "\(lHex)_\(vHex)_\(pHex)_\(prod)"
                if seenDev.contains(key) { continue }
                seenDev.insert(key)

                let busNum = loc > 0 ? Int(loc >> 24) : 0
                let busLabel = ctrls.first(where: { $0.busNumber == String(format: "%02X", busNum) })?.name ?? (busNum > 0 ? "USB Bus \(busNum)" : "USB Bus")
                let bcdStr = bcd > 0 ? String(format: "%x.%02x", (bcd >> 8) & 0xFF, bcd & 0xFF) : ""
                let req = (props["kUSBCurrentRating"] as? NSNumber)?.intValue ?? 0
                let avail = (props["Bus Power Available"] as? NSNumber)?.intValue ?? 0
                let extra = (props["kUSBDeviceExtraPower"] as? NSNumber)?.intValue ?? 0
                let isHub = prod.lowercased().contains("hub") || ((props["bDeviceClass"] as? NSNumber)?.intValue == 9)
                let lower = (prod + " " + vend).lowercased()
                let isDisk = !isHub && (lower.contains("storage") || lower.contains("ssd") || lower.contains("flash") || lower.contains("disk") || lower.contains("reader") || lower.contains("nvme") || lower.contains("jmicron") || lower.contains("realtek rtl92") || lower.contains("asmedia"))
                let matchedVol = isDisk ? vols.first : nil
                let resolvedVendor: String = {
                    if !vend.isEmpty { return vend }
                    switch idV {
                    case 0x046D: return "Logitech"
                    case 0x05AC: return "Apple Inc."
                    case 0x0A5C: return "Broadcom Corp."
                    case 0x8087: return "Intel Corp."
                    case 0x045E: return "Microsoft"
                    case 0x1532: return "Razer"
                    case 0x04F2: return "Chicony"
                    case 0x0C45: return "Sonix Technology"
                    case 0x05E3: return "Genesys Logic"
                    case 0x1235: return "Focusrite"
                    case 0x1397: return "Behringer"
                    default: return ""
                    }
                }()

                let knownProduct: String? = {
                    switch (idV, idP) {
                    case (0x046D, 0x0825): return "Logitech Webcam C270"
                    case (0x046D, 0x0826): return "Logitech HD Webcam C525"
                    case (0x046D, 0x081B): return "Logitech Webcam C310"
                    case (0x046D, 0x082D): return "Logitech HD Pro Webcam C920"
                    case (0x046D, 0x0892): return "Logitech HD Pro Webcam C920"
                    case (0x046D, 0x085C): return "Logitech C922 Pro Stream Webcam"
                    case (0x046D, 0x08E5): return "Logitech C920 HD Pro Webcam"
                    case (0x046D, 0x085E): return "Logitech BRIO 4K Stream Edition"
                    default:
                        if idV == 0x046D && (idP & 0xFF00) == 0x0800 {
                            return "Logitech Webcam (\(pHex))"
                        }
                        return nil
                    }
                }()

                let generic = prod.isEmpty || prod == "IOUSBHostDevice" || prod == "IOUSBDevice" || prod == "AppleUSBHostDevice"
                let displayName: String = {
                    if !generic { return prod }
                    if let kp = knownProduct { return kp }
                    if !vHex.isEmpty && !pHex.isEmpty { return "USB Device (\(vHex):\(pHex))" }
                    return "USB Device"
                }()
                let pInfo = resolveUSBPortInfo(for: svc)

                devs.append(USBDeviceItem(id: key, name: displayName, manufacturer: resolvedVendor, vendorID: vHex, productID: pHex, serialNumber: serial, speed: speeds[(props["Device Speed"] as? NSNumber)?.intValue ?? -1] ?? "", locationID: lHex, bcdDevice: bcdStr, currentRequired: req > 0 ? "\(req) mA" : "", currentAvailable: avail > 0 ? "\(avail * 2) mA" : "", extraCurrent: extra > 0 ? "\(extra) mA" : "", busName: busLabel, mountPath: matchedVol?.1, volumeName: matchedVol?.0, isHub: isHub, usbPortPath: pInfo?.portPath, usbConnectorType: pInfo?.connectorType))
            }
        }
        devs.sort { $0.locationID < $1.locationID }
        return (ctrls, devs)
    }
}
