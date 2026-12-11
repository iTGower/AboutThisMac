//
//  HCBluetoothViewModel.swift
//  About This Mac
//
//  Created by iTGemini on 01.12.2026.
//

import Foundation
import IOBluetooth
import IOKit
import Combine
@preconcurrency import UserNotifications

struct BluetoothControllerInfo {
    var chipset: String? = nil
    var transport: String? = nil
    var usbPortPath: String? = nil
    var usbConnectorType: Int? = nil // 255 = Internal, 0 = Type-A, 3 = USB 3 и т.д.
    var bluetoothVersion: String? = nil
    var firmwareVersion: String? = nil
    var vendorProductIDs: String? = nil
    var state: String? = nil
}

struct BluetoothDeviceItem: Identifiable {
    let id: String
    let name: String
    let address: String
    let isConnected: Bool
    let systemIconName: String
    let deviceType: String
    var batteryLevel: Int?
    let rssi: Int?
    var firmwareVersion: String? = nil
    var vendorProductIDs: String? = nil
}

@MainActor
final class BluetoothViewModel: ObservableObject {
    @Published var isPoweredOn: Bool = false
    @Published var hasHardware: Bool = true
    @Published var isLoading: Bool = false
    @Published var controllerAddress: String = "—"
    @Published var controllerInfo = BluetoothControllerInfo()
    @Published var devices: [BluetoothDeviceItem] = []
    @Published var busyDeviceIDs: Set<String> = []
    @Published var isRestartingDaemon: Bool = false
    
    private var refreshTask: Task<Void, Never>?
    
    init() {
        // Вызов refresh() перенесён в .onAppear во View
    }
    
    func refresh() {
        refreshTask?.cancel()
        isLoading = true
        
        refreshTask = Task.detached(priority: .userInitiated) {
            let usbInfo = Self.detectUSBBluetoothPort(activeVendorProductIDs: nil)
            let parsed = Self.fetchSystemProfilerBluetoothInfo()
            
            let hardwareDetected = (usbInfo != nil)
            || (parsed.isPoweredOn != nil)
            || (parsed.controllerAddress != nil)
            || (parsed.controllerInfo.chipset != nil)
            || (parsed.controllerInfo.vendorProductIDs != nil)
            
            var ioBtPowered = false
            var ioBtAddress = "—"
            var initialDevices: [BluetoothDeviceItem] = []
            
            if hardwareDetected {
                if let controller = IOBluetoothHostController.default() {
                    ioBtPowered = (controller.powerState == kBluetoothHCIPowerStateON)
                    let rawAddr = controller.addressAsString()?.uppercased() ?? ""
                    if !rawAddr.isEmpty && rawAddr != "00:00:00:00:00:00" && rawAddr != "00-00-00-00-00-00" {
                        ioBtAddress = rawAddr
                    }
                }
                
                if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
                    initialDevices = paired.map { device in
                        let connected = device.isConnected()
                        let address = (device.addressString ?? "—").uppercased()
                        let name = (device.name?.isEmpty == false) ? device.name! : address
                        let rawBattery = device.value(forKey: "batteryPercentSingle") as? Int
                        let battery = (rawBattery != nil && rawBattery! > 0) ? rawBattery : nil
                        let rawRSSI = Int(device.rawRSSI())
                        let rssiValue: Int? = (connected && rawRSSI != 127 && rawRSSI != 0) ? rawRSSI : nil
                        
                        let (icon, typeLabel) = Self.classifyByNameAndType(
                            name: name,
                            major: device.deviceClassMajor,
                            minor: device.deviceClassMinor,
                            minorTypeString: nil
                        )
                        
                        return BluetoothDeviceItem(
                            id: address,
                            name: name,
                            address: address,
                            isConnected: connected,
                            systemIconName: icon,
                            deviceType: typeLabel,
                            batteryLevel: battery,
                            rssi: rssiValue
                        )
                    }
                }
            }
            
            if Task.isCancelled { return }
            
            var updatedDevices = parsed.devices
            if !initialDevices.isEmpty {
                updatedDevices = initialDevices
                for index in updatedDevices.indices {
                    let addr = updatedDevices[index].address.replacingOccurrences(of: "-", with: ":")
                    if let spDevice = parsed.devices.first(where: { $0.address.replacingOccurrences(of: "-", with: ":") == addr }) {
                        updatedDevices[index].firmwareVersion = spDevice.firmwareVersion
                        updatedDevices[index].vendorProductIDs = spDevice.vendorProductIDs
                        if updatedDevices[index].batteryLevel == nil {
                            updatedDevices[index].batteryLevel = spDevice.batteryLevel
                        }
                    }
                }
            }
            
            for index in updatedDevices.indices where updatedDevices[index].isConnected && updatedDevices[index].batteryLevel == nil {
                if Task.isCancelled { return }
                let dev = updatedDevices[index]
                if let ioregBattery = Self.fetchBatteryFallback(address: dev.address, name: dev.name) {
                    updatedDevices[index].batteryLevel = ioregBattery
                }
            }
            
            let finalSortedDevices = Self.sortDevices(updatedDevices)
            let finalPowered = hardwareDetected ? (parsed.isPoweredOn ?? ioBtPowered) : false
            
            let finalAddress: String
            if finalPowered {
                if let spAddr = parsed.controllerAddress, !spAddr.isEmpty, spAddr != "00:00:00:00:00:00" {
                    finalAddress = spAddr
                } else {
                    finalAddress = ioBtAddress
                }
            } else {
                finalAddress = "—"
            }
            
            await MainActor.run {
                self.hasHardware = hardwareDetected
                self.controllerInfo = parsed.controllerInfo
                self.isPoweredOn = finalPowered
                self.controllerAddress = finalAddress
                self.devices = finalSortedDevices
                self.isLoading = false
                self.checkLowBatteryNotifications()
            }
        }
    }
    nonisolated private static func sortDevices(_ list: [BluetoothDeviceItem]) -> [BluetoothDeviceItem] {
        list.sorted {
            if $0.isConnected != $1.isConnected {
                return $0.isConnected && !$1.isConnected
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
    
    private struct ParsedBluetoothResult {
        var isPoweredOn: Bool?
        var controllerAddress: String?
        var controllerInfo: BluetoothControllerInfo
        var devices: [BluetoothDeviceItem]
    }
    
    nonisolated private static func fetchSystemProfilerBluetoothInfo() -> ParsedBluetoothResult {
        var info = BluetoothControllerInfo()
        var isPoweredOn: Bool? = nil
        var controllerAddress: String? = nil
        var parsedDevices: [BluetoothDeviceItem] = []
        
        let output = run("system_profiler SPBluetoothDataType -json 2>/dev/null")
        if let data = output.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rootArray = json["SPBluetoothDataType"] as? [[String: Any]],
           let root = rootArray.first {
            
            if let props = root["controller_properties"] as? [String: Any] {
                let invalidValues = ["unknown", "not available", "n/a", "null", ""]
                
                if let stateStr = props["controller_state"] as? String {
                    let sLower = stateStr.lowercased()
                    if sLower.contains("on") || sLower.contains("вкл") {
                        isPoweredOn = true
                    } else if sLower.contains("off") || sLower.contains("выкл") {
                        isPoweredOn = false
                    }
                }
                
                if let addr = props["controller_address"] as? String {
                    controllerAddress = addr.uppercased()
                }
                
                if let chipset = props["controller_chipset"] as? String,
                   !invalidValues.contains(chipset.lowercased().trimmingCharacters(in: .whitespaces)) {
                    info.chipset = chipset
                } else if let manufacturer = props["controller_manufacturer"] as? String,
                          !invalidValues.contains(manufacturer.lowercased().trimmingCharacters(in: .whitespaces)) {
                    info.chipset = manufacturer
                }
                
                if let transport = props["controller_transport"] as? String,
                   !invalidValues.contains(transport.lowercased()) {
                    info.transport = transport
                }
                
                if let fw = (props["controller_firmwareVersion"] ?? props["controller_firmware_version"]) as? String,
                   !invalidValues.contains(fw.lowercased()) {
                    info.firmwareVersion = fw
                }
                
                if let btVer = props["controller_bluetooth_version"] as? String,
                   !invalidValues.contains(btVer.lowercased()) {
                    info.bluetoothVersion = btVer
                } else if let lmp = props["controller_lmp_version"] as? String,
                          !invalidValues.contains(lmp.lowercased()) {
                    info.bluetoothVersion = mapLMPToBluetoothVersion(lmp)
                }
                
                let vendor = props["controller_vendorID"] as? String ?? ""
                let product = props["controller_productID"] as? String ?? ""
                if !vendor.isEmpty && !product.isEmpty {
                    info.vendorProductIDs = vendor + ":" + product
                }
            }
            
            let connectedList = root["device_connected"] as? [[String: Any]] ?? []
            let notConnectedList = root["device_not_connected"] as? [[String: Any]] ?? []
            
            func parseDeviceEntries(_ list: [[String: Any]], connected: Bool) {
                for entry in list {
                    for (deviceNameKey, value) in entry {
                        guard let devDict = value as? [String: Any] else { continue }
                        let rawAddr = (devDict["device_address"] as? String ?? "—").uppercased()
                        let name = deviceNameKey.isEmpty ? rawAddr : deviceNameKey
                        let minorType = devDict["device_minorType"] as? String
                        var battery: Int? = nil
                        if let batStr = devDict["device_batteryLevelMain"] as? String {
                            let digits = batStr.filter { $0.isNumber }
                            battery = Int(digits)
                        }
                        var rssiVal: Int? = nil
                        if let rssiInt = devDict["device_rssi"] as? Int {
                            rssiVal = rssiInt
                        } else if let rssiStr = devDict["device_rssi"] as? String, let val = Int(rssiStr) {
                            rssiVal = val
                        }
                        let fw = (devDict["device_firmwareVersion"] ?? devDict["device_firmware_version"]) as? String
                        let vid = devDict["device_vendorID"] as? String ?? ""
                        let pid = devDict["device_productID"] as? String ?? ""
                        let ids = (!vid.isEmpty && !pid.isEmpty) ? (vid + ":" + pid) : nil
                        let (icon, typeLabel) = classifyByNameAndType(name: name, major: 0, minor: 0, minorTypeString: minorType)
                        parsedDevices.append(BluetoothDeviceItem(
                            id: rawAddr,
                            name: name,
                            address: rawAddr,
                            isConnected: connected,
                            systemIconName: icon,
                            deviceType: typeLabel,
                            batteryLevel: battery,
                            rssi: rssiVal,
                            firmwareVersion: fw,
                            vendorProductIDs: ids
                        ))
                    }
                }
            }
            parseDeviceEntries(connectedList, connected: true)
            parseDeviceEntries(notConnectedList, connected: false)
        }
        
        if let usbInfo = detectUSBBluetoothPort(activeVendorProductIDs: info.vendorProductIDs) {
            info.usbPortPath = usbInfo.portPath
            info.usbConnectorType = usbInfo.connectorType
            if info.chipset == nil { info.chipset = usbInfo.name }
            if info.transport == nil { info.transport = "USB" }
            if info.vendorProductIDs == nil && !usbInfo.ids.isEmpty { info.vendorProductIDs = usbInfo.ids }
        }
        
        return ParsedBluetoothResult(
            isPoweredOn: isPoweredOn,
            controllerAddress: controllerAddress,
            controllerInfo: info,
            devices: parsedDevices
        )
    }
    nonisolated private static func fetchBatteryFallback(address: String, name: String) -> Int? {
        let cleanAddr = address.lowercased().replacingOccurrences(of: ":", with: "-")
        let cleanAddrColon = address.lowercased().replacingOccurrences(of: "-", with: ":")
        let lowerName = name.lowercased()
        
        let accpsOut = run("pmset -g accps 2>/dev/null")
        for line in accpsOut.components(separatedBy: "\n") {
            let lineLower = line.lowercased()
            if (!lowerName.isEmpty && lineLower.contains(lowerName)) ||
                (!cleanAddr.isEmpty && lineLower.contains(cleanAddr)) ||
                (!cleanAddrColon.isEmpty && lineLower.contains(cleanAddrColon)) {
                for part in line.components(separatedBy: .whitespaces) where part.contains("%") {
                    let digits = part.filter { $0.isNumber }
                    if let val = Int(digits), val > 0 && val <= 100 {
                        return val
                    }
                }
            }
        }
        
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOService"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            
            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                
                guard let batProp = IORegistryEntryCreateCFProperty(service, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int,
                      batProp > 0 && batProp <= 100 else {
                    continue
                }
                
                let addrProp = (IORegistryEntryCreateCFProperty(service, "DeviceAddress" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? "").lowercased()
                let prodProp = (IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String ?? "").lowercased()
                
                if (!addrProp.isEmpty && (addrProp.contains(cleanAddr) || addrProp.contains(cleanAddrColon))) ||
                    (!prodProp.isEmpty && !lowerName.isEmpty && (prodProp.contains(lowerName) || lowerName.contains(prodProp))) {
                    return batProp
                }
            }
        }
        
        let defaultsOut = run("defaults read /Library/Preferences/com.apple.Bluetooth 2>/dev/null")
        let blocks = defaultsOut.components(separatedBy: ";")
        for block in blocks {
            let blockLower = block.lowercased()
            if (!cleanAddr.isEmpty && blockLower.contains(cleanAddr)) ||
                (!cleanAddrColon.isEmpty && blockLower.contains(cleanAddrColon)) {
                for line in block.components(separatedBy: "\n") where line.contains("BatteryPercent") {
                    let digits = line.components(separatedBy: "=").last?.filter { $0.isNumber } ?? ""
                    if let val = Int(digits), val > 0 && val <= 100 {
                        return val
                    }
                }
            }
        }
        
        return nil
    }
    
    nonisolated private static func detectUSBBluetoothPort(activeVendorProductIDs: String? = nil) -> (name: String, ids: String, portPath: String?, connectorType: Int?)? {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        
        let knownBluetoothVendors: [Int] = [0x8087, 0x0A5C, 0x0A12, 0x0B05, 0x0489, 0x13D3, 0x05AC, 0x04CA, 0x0BDA]
        var candidates: [(name: String, ids: String, portPath: String?, connectorType: Int?, isActive: Bool)] = []
        
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            
            let vendorID = IORegistryEntryCreateCFProperty(device, "idVendor" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let productID = IORegistryEntryCreateCFProperty(device, "idProduct" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let deviceClass = IORegistryEntryCreateCFProperty(device, "bDeviceClass" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            
            var nameBuffer = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(device, &nameBuffer)
            let usbName = String(decoding: nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let lowerName = usbName.lowercased()
            
            let isAppleBT = (vendorID == 0x05AC) && (lowerName.contains("bluetooth") || productID == 0x8290 || productID == 0x8294 || productID == 0x8296 || productID == 0x828D)
            let isBluetooth = (deviceClass == 0xE0) ||
            lowerName.contains("bluetooth") ||
            isAppleBT ||
            (vendorID != 0x05AC && knownBluetoothVendors.contains(vendorID))
            
            if isBluetooth && vendorID != 0 {
                let ids = String(format: "0x%04X:0x%04X", vendorID, productID)
                let cleanName = usbName.isEmpty ? (vendorID == 0x8087 ? "Intel Wireless Bluetooth" : "USB Bluetooth Adapter") : usbName
                let portInfo = extractUSBPortPath(for: device)
                
                let matchesActiveID = activeVendorProductIDs?.lowercased().contains(String(format: "%04x", productID)) ?? false
                let isNamedController = lowerName.contains("bluetooth")
                candidates.append((cleanName, ids, portInfo?.path, portInfo?.connectorType, matchesActiveID || isNamedController))
            }
        }
        
        if let best = candidates.first(where: { $0.isActive }) ?? candidates.first {
            return (best.name, best.ids, best.portPath, best.connectorType)
        }
        return nil
    }
    
    nonisolated private static func extractUSBPortPath(for device: io_registry_entry_t) -> (path: String, connectorType: Int?)? {
        var currentEntry = device
        IOObjectRetain(currentEntry)
        defer { IOObjectRelease(currentEntry) }
        
        var portName: String? = nil
        var controllerName: String? = nil
        var connectorType: Int? = nil
        
        for _ in 0..<8 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(currentEntry, kIOServicePlane, &parent) == KERN_SUCCESS else {
                break
            }
            IOObjectRelease(currentEntry)
            currentEntry = parent
            
            var nameBuf = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(currentEntry, &nameBuf)
            let rawName = String(decoding: nameBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let cleanName = rawName.components(separatedBy: "@").first ?? rawName
            
            if portName == nil && (cleanName.hasPrefix("HS") || cleanName.hasPrefix("SS") || cleanName.hasPrefix("PRT")) {
                portName = cleanName
                
                if let connectorVal = IORegistryEntryCreateCFProperty(currentEntry, "UsbConnector" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int {
                    connectorType = connectorVal
                } else if let connectorData = IORegistryEntryCreateCFProperty(currentEntry, "UsbConnector" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
                          let firstByte = connectorData.first {
                    connectorType = Int(firstByte)
                }
            }
            
            if controllerName == nil && (cleanName.hasPrefix("XHC") || cleanName.hasPrefix("EHC") || cleanName.hasPrefix("AS43")) {
                controllerName = cleanName
                break
            }
        }
        
        if let ctrl = controllerName, let port = portName {
            return ("\(ctrl): \(port)", connectorType)
        } else if let port = portName {
            return (port, connectorType)
        }
        return nil
    }
    
    nonisolated private static func mapLMPToBluetoothVersion(_ lmp: String) -> String {
        let lower = lmp.lowercased()
        if lower.contains("0xc") || lower.contains("12") { return "5.3 (" + lmp + ")" }
        if lower.contains("0xb") || lower.contains("11") { return "5.2 (" + lmp + ")" }
        if lower.contains("0xa") || lower.contains("10") { return "5.1 (" + lmp + ")" }
        if lower.contains("0x9") || lower.contains("9")  { return "5.0 (" + lmp + ")" }
        if lower.contains("0x8") || lower.contains("8")  { return "4.2 (" + lmp + ")" }
        if lower.contains("0x7") || lower.contains("7")  { return "4.1 (" + lmp + ")" }
        if lower.contains("0x6") || lower.contains("6")  { return "4.0 (" + lmp + ")" }
        return lmp
    }
    
    nonisolated private static func run(_ command: String, timeout: TimeInterval = 3.0) -> String {
        let task = Process()
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        task.arguments = ["-c", command]
        task.launchPath = "/bin/zsh"
        
        do {
            try task.run()
        } catch {
            return ""
        }
        
        let deadline = Date().addingTimeInterval(timeout)
        while task.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        
        if task.isRunning {
            task.terminate()
            return ""
        }
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }
    nonisolated private static func classifyByNameAndType(name: String, major: BluetoothDeviceClassMajor, minor: BluetoothDeviceClassMinor, minorTypeString: String?) -> (String, String) {
        let lowerName = name.lowercased()
        let lowerMinorType = (minorTypeString ?? "").lowercased()
        if lowerName.contains("iphone") {
            return ("iphone", NSLocalizedString("bluetooth.type.phone", value: "Телефон", comment: ""))
        }
        if lowerName.contains("ipad") {
            return ("ipad", "iPad")
        }
        if lowerName.contains("mac mini") {
            return ("macmini", NSLocalizedString("bluetooth.type.computer", value: "Компьютер", comment: ""))
        }
        if lowerName.contains("imac") {
            return ("desktopcomputer", NSLocalizedString("bluetooth.type.computer", value: "Компьютер", comment: ""))
        }
        if lowerName.contains("macbook") {
            return ("laptopcomputer", NSLocalizedString("bluetooth.type.computer", value: "Компьютер", comment: ""))
        }
        if lowerName.contains("mac studio") {
            return ("macstudio", NSLocalizedString("bluetooth.type.computer", value: "Компьютер", comment: ""))
        }
        if lowerName.contains("airpods") {
            return ("airpodspro", "AirPods")
        }
        if lowerName.contains("watch") {
            return ("applewatch", "Apple Watch")
        }
        if lowerMinorType == "headset" || lowerMinorType == "headphones" || major == kBluetoothDeviceClassMajorAudio {
            if lowerMinorType == "speaker" || lowerName.contains("edifier") || lowerName.contains("speaker") || minor == kBluetoothDeviceClassMinorAudioLoudspeaker {
                return ("hifispeaker", NSLocalizedString("bluetooth.type.speaker", value: "Аудиосистема", comment: ""))
            } else {
                return ("headphones", NSLocalizedString("bluetooth.type.headphones", value: "Наушники / Гарнитура", comment: ""))
            }
        }
        if lowerMinorType == "speaker" {
            return ("hifispeaker", NSLocalizedString("bluetooth.type.speaker", value: "Аудиосистема", comment: ""))
        }
        if lowerMinorType == "mouse" || lowerName.contains("mouse") || (major == kBluetoothDeviceClassMajorPeripheral && (minor & 0x20) != 0) {
            return ("magicmouse", NSLocalizedString("bluetooth.type.mouse", value: "Мышь", comment: ""))
        }
        if lowerMinorType == "trackpad" || lowerName.contains("trackpad") {
            return ("rectangle.and.hand.point.up.left", NSLocalizedString("bluetooth.type.trackpad", value: "Трекпад", comment: ""))
        }
        if lowerMinorType == "keyboard" || lowerName.contains("keyboard") || (major == kBluetoothDeviceClassMajorPeripheral && (minor & 0x10) != 0) {
            return ("keyboard", NSLocalizedString("bluetooth.type.keyboard", value: "Клавиатура", comment: ""))
        }
        if major == kBluetoothDeviceClassMajorPeripheral {
            return ("gamecontroller", NSLocalizedString("bluetooth.type.peripheral", value: "Периферия", comment: ""))
        }
        if major == kBluetoothDeviceClassMajorPhone {
            return ("iphone", NSLocalizedString("bluetooth.type.phone", value: "Телефон", comment: ""))
        }
        if major == kBluetoothDeviceClassMajorComputer {
            return ("laptopcomputer", NSLocalizedString("bluetooth.type.computer", value: "Компьютер", comment: ""))
        }
        return ("wave.3.right", NSLocalizedString("bluetooth.type.device", value: "Bluetooth-устройство", comment: ""))
    }

    func setPower(_ enabled: Bool) {
        isPoweredOn = enabled
        Task.detached(priority: .userInitiated) {
            if let handle = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW),
               let sym = dlsym(handle, "IOBluetoothPreferenceSetControllerPowerState") {
                typealias SetPowerFn = @convention(c) (Int32) -> Void
                let fn = unsafeBitCast(sym, to: SetPowerFn.self)
                fn(enabled ? 1 : 0)
            }
            try? await Task.sleep(nanoseconds: 900_000_000)
            await MainActor.run { [weak self] in
                self?.refresh()
            }
        }
    }

    func toggleConnection(for device: BluetoothDeviceItem) {
        let addr = device.address
        guard addr != "—", !busyDeviceIDs.contains(addr) else { return }
        busyDeviceIDs.insert(addr)
        let shouldConnect = !device.isConnected

        Task.detached(priority: .userInitiated) {
            if let btDevice = IOBluetoothDevice(addressString: addr) {
                if shouldConnect {
                    _ = btDevice.openConnection()
                } else {
                    _ = btDevice.closeConnection()
                }
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            await MainActor.run { [weak self] in
                self?.busyDeviceIDs.remove(addr)
                self?.refresh()
            }
        }
    }

    func restartBluetoothDaemon() {
        guard !isRestartingDaemon else { return }
        isRestartingDaemon = true
        Task.detached(priority: .userInitiated) {
            let script = "do shell script \"/usr/bin/killall -9 bluetoothd\" with administrator privileges"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { [weak self] in
                self?.isRestartingDaemon = false
                self?.refresh()
            }
        }
    }

    private static var notifiedLowBattery: [String: Date] = [:]

    func checkLowBatteryNotifications() {
        let now = Date()
        for dev in devices where dev.isConnected {
            guard let level = dev.batteryLevel, level <= 15 else { continue }
            if let last = Self.notifiedLowBattery[dev.address], now.timeIntervalSince(last) < 14400 {
                continue
            }
            Self.notifiedLowBattery[dev.address] = now
            let title = "Bluetooth · \(dev.name)"
            let body = String(format: NSLocalizedString("bluetooth.low_battery", value: "Низкий заряд батареи: %d%%", comment: ""), level)
            let identifier = "bt-low-\(dev.address)"
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
                guard granted else { return }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                let req = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req)
            }
        }
    }

}
