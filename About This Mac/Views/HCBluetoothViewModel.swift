//
//  HCBluetoothViewModel.swift
//  About This Mac
//
//  Created by iTGemini on 01.12.2026.
//

import Foundation
import AppKit
@preconcurrency import IOBluetooth
import IOKit
import Combine
@preconcurrency import UserNotifications


func resolveBluetoothVendorName(from ids: String?) -> String? {
    guard let ids, !ids.isEmpty else { return nil }
    let vidHex = ids.split(separator: ":").first.map { String($0).uppercased() } ?? ""
    guard let vid = UInt16(vidHex, radix: 16) else { return nil }
    switch vid {
    case 0x004C, 0x05AC: return "Apple Inc."
    case 0x0002, 0x8087, 0x8086: return "Intel Corp."
    case 0x000F, 0x0A5C: return "Broadcom Corp."
    case 0x000A, 0x001D, 0x0CF3: return "Qualcomm Atheros"
    case 0x005D, 0x0BDA: return "Realtek Semiconductor"
    case 0x0046, 0x0E8D: return "MediaTek Inc."
    case 0x0A12: return "Cambridge Silicon Radio (CSR)"
    case 0x04B4, 0x0009: return "Infineon / Cypress"
    case 0x0059: return "Nordic Semiconductor"
    case 0x000D: return "Texas Instruments"
    case 0x00D2: return "Dialog Semiconductor"
    case 0x0B05: return "ASUS"
    case 0x2357, 0x2C0A: return "TP-Link"
    case 0x2001: return "D-Link"
    case 0x050D: return "Belkin"
    case 0x413C: return "Dell"
    case 0x17EF: return "Lenovo"
    case 0x03F0: return "HP Inc."
    case 0x13D3: return "IMC Networks / AzureWave"
    case 0x0489: return "Foxconn / Hon Hai"
    case 0x04CA: return "Lite-On Technology"
    case 0x04F2: return "Chicony Electronics"
    case 0x2B89, 0x33FA: return "Ugreen"
    case 0x26BD: return "Baseus"
    case 0x7392: return "Edimax"
    case 0x01DA, 0x046D: return "Logitech"
    case 0x0006, 0x045E: return "Microsoft"
    case 0x012D, 0x054C: return "Sony Corporation"
    case 0x009E: return "Bose Corporation"
    case 0x0211, 0x05FC: return "Harman / JBL"
    case 0x0494, 0x1395: return "Sennheiser"
    case 0x0103: return "Bang & Olufsen"
    case 0x0067: return "Jabra (GN Audio)"
    case 0x022B: return "Anker / Soundcore"
    case 0x0075, 0x04E8: return "Samsung Electronics"
    case 0x038F, 0x2717: return "Xiaomi"
    case 0x010F, 0x12D1: return "Huawei"
    case 0x00E0, 0x18D1: return "Google"
    case 0x0171: return "Amazon"
    case 0x1532: return "Razer"
    case 0x1038: return "SteelSeries"
    case 0x015D, 0x3434: return "Keychron"
    case 0x057E: return "Nintendo"
    case 0x28DE: return "Valve"
    case 0x0826: return "Nothing Technology"
    case 0x0087: return "Garmin"
    case 0x006B: return "Polar"
    case 0x2DC8: return "8BitDo"
    case 0x3537: return "GameSir"
    case 0x0BB4: return "HTC"
    case 0x2D40: return "Pico Interactive"
    case 0x3318: return "XREAL"
    case 0x047D: return "Kensington"
    case 0x056E: return "Elecom"
    case 0x24AE: return "Rapoo"
    case 0x22B8: return "Motorola"
    case 0x2A70: return "OnePlus"
    case 0x22D9: return "OPPO / Realme"
    default: return nil
    }
}

struct BluetoothControllerInfo {
    var chipset: String? = nil
    var transport: String? = nil
    var usbPortPath: String? = nil
    var usbConnectorType: Int? = nil // 255 = Internal, 0 = Type-A, 3 = USB 3 и т.д.
    var bluetoothVersion: String? = nil
    var firmwareVersion: String? = nil
    var vendorProductIDs: String? = nil
    var services: String? = nil
    var servicesMask: String? = nil
    var discoverable: String? = nil
    var lmpSubversion: String? = nil
    var autoSeek: String? = nil
    var wakeSupported: String? = nil
    var state: String? = nil
}

struct BluetoothDeviceItem: Identifiable, Codable {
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
    var services: String? = nil
    var servicesMask: String? = nil
    var discoverable: String? = nil
    var lmpSubversion: String? = nil
    var autoSeek: String? = nil
    var wakeSupported: String? = nil
}

@MainActor
final class BluetoothViewModel: NSObject, ObservableObject {
    @Published var isPoweredOn: Bool = false
    @Published var hasHardware: Bool = true
    @Published var isLoading: Bool = false
    @Published var isTogglingPower: Bool = false
    private var lastManualToggleDate: Date = .distantPast
    private var nearbyRescanWorkItem: DispatchWorkItem?
    private var shouldAutoScanNearby: Bool = false
    @Published var controllerAddress: String = "—"
    @Published var controllerInfo = BluetoothControllerInfo()
    @Published var devices: [BluetoothDeviceItem] = []
    @Published var nearbyDevices: [BluetoothDeviceItem] = []
    @Published var isScanningNearby: Bool = false
    @Published var busyDeviceIDs: Set<String> = []
    @Published var isRestartingDaemon: Bool = false
    
    private var refreshTask: Task<Void, Never>?
    private var hotPlugWorkItem: DispatchWorkItem?
    private var deviceInquiry: IOBluetoothDeviceInquiry?
    private var activePairSession: IOBluetoothDevicePair?
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var cachedAccessories: [String: BluetoothDeviceItem] = [:]
    
    private static let cachedAccessoriesDefaultsKey = "AboutThisMac.SavedBluetoothAccessories.v1"

    private static func loadSavedAccessories() -> [String: BluetoothDeviceItem] {
        guard let data = UserDefaults.standard.data(forKey: cachedAccessoriesDefaultsKey),
              let decoded = try? JSONDecoder().decode([String: BluetoothDeviceItem].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func persistSavedAccessories() {
        if let data = try? JSONEncoder().encode(cachedAccessories) {
            UserDefaults.standard.set(data, forKey: Self.cachedAccessoriesDefaultsKey)
        }
    }

    override init() {
        let saved = Self.loadSavedAccessories()
        self.cachedAccessories = saved
        if !saved.isEmpty {
            let offlineInitial = saved.values.map { item in
                BluetoothDeviceItem(
                    id: item.id,
                    name: item.name,
                    address: item.address,
                    isConnected: false,
                    systemIconName: item.systemIconName,
                    deviceType: item.deviceType,
                    batteryLevel: nil,
                    rssi: nil,
                    firmwareVersion: item.firmwareVersion,
                    vendorProductIDs: item.vendorProductIDs
                )
            }
            self.devices = Self.sortDevices(offlineInitial)
        }
        super.init()
        setupHotPlugObservers()
    }

    isolated deinit {
        stopNearbyDiscovery()
        connectNotification?.unregister()
        disconnectNotifications.values.forEach { $0.unregister() }
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    private func setupHotPlugObservers() {
        // 1. Уведомления о включении/выключении контроллера и изменении статуса Bluetooth в macOS
        let dnc = DistributedNotificationCenter.default()
        for name in [
            "IOBluetoothHostControllerPoweredOnNotification",
            "IOBluetoothHostControllerPoweredOffNotification"
        ] {
            dnc.addObserver(self, selector: #selector(handleBluetoothHotPlugEvent(_:)), name: NSNotification.Name(name), object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(handleBluetoothHotPlugEvent(_:)), name: NSNotification.Name(name), object: nil)
        }

        // 2. Уведомления IOBluetooth о горячем подключении любого устройства
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(handleDeviceConnected(_:device:)))
    }

    @objc nonisolated private func handleBluetoothHotPlugEvent(_ notification: Notification) {
        let name = notification.name.rawValue
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if name == "com.apple.bluetooth.status" && (self.isScanningNearby || self.isLoading) {
                return
            }
            self.scheduleHotPlugRefresh(delay: 0.65)
        }
    }

    @objc nonisolated private func handleDeviceConnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        let addr = device?.addressString?.replacingOccurrences(of: "-", with: ":").uppercased()
        nonisolated(unsafe) let devRef = device
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let devRef, let addr {
                self.disconnectNotifications[addr]?.unregister()
                if let sub = devRef.register(forDisconnectNotification: self, selector: #selector(self.handleDeviceDisconnected(_:device:))) {
                    self.disconnectNotifications[addr] = sub
                }
            }
            self.scheduleHotPlugRefresh(delay: 0.25)
        }
    }

    @objc nonisolated private func handleDeviceDisconnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        DispatchQueue.main.async { [weak self] in
            self?.scheduleHotPlugRefresh(delay: 0.25)
        }
    }

    private func scheduleHotPlugRefresh(delay: TimeInterval) {
        hotPlugWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refresh()
        }
        hotPlugWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func registerDisconnectWatchers(for devices: [BluetoothDeviceItem]) {
        for dev in devices where dev.isConnected {
            let normAddr = dev.address.replacingOccurrences(of: "-", with: ":").uppercased()
            guard normAddr != "—", disconnectNotifications[normAddr] == nil else { continue }
            let hyphenAddr = normAddr.replacingOccurrences(of: ":", with: "-").lowercased()
            if let btDev = IOBluetoothDevice(addressString: normAddr) ?? IOBluetoothDevice(addressString: hyphenAddr),
               let sub = btDev.register(forDisconnectNotification: self, selector: #selector(handleDeviceDisconnected(_:device:))) {
                disconnectNotifications[normAddr] = sub
            }
        }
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
            
            var updatedDevices = initialDevices
            for index in updatedDevices.indices {
                let addr = updatedDevices[index].address.replacingOccurrences(of: "-", with: ":").uppercased()
                if let spDevice = parsed.devices.first(where: { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == addr }) {
                    updatedDevices[index].firmwareVersion = spDevice.firmwareVersion
                    updatedDevices[index].vendorProductIDs = spDevice.vendorProductIDs
                    if updatedDevices[index].batteryLevel == nil {
                        updatedDevices[index].batteryLevel = spDevice.batteryLevel
                    }
                }
            }
            for spDevice in parsed.devices {
                let addr = spDevice.address.replacingOccurrences(of: "-", with: ":").uppercased()
                if !updatedDevices.contains(where: { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == addr }) {
                    updatedDevices.append(spDevice)
                }
            }
            
            for index in updatedDevices.indices where updatedDevices[index].isConnected && updatedDevices[index].batteryLevel == nil {
                if Task.isCancelled { return }
                let dev = updatedDevices[index]
                if let ioregBattery = Self.fetchBatteryFallback(address: dev.address, name: dev.name) {
                    updatedDevices[index].batteryLevel = ioregBattery
                }
            }
            
            // 1. Фильтруем облачные устройства Continuity/iCloud (CloudPairedDevicesZone: iMac, Mac mini, iPad, iPhone в простое),
            //    оставляя все подключённые устройства и все сопряжённые аксессуары (как «Мои устройства» в Системных настройках)
            let myDevicesOnly = updatedDevices.filter { dev in
                if dev.isConnected { return true }
                let lowerName = dev.name.lowercased()
                let lowerType = dev.deviceType.lowercased()
                let isCloudHostDevice =
                    lowerType.contains("телефон") || lowerType.contains("phone") ||
                    lowerType.contains("планшет") || lowerType.contains("tablet") || lowerType.contains("pda") ||
                    lowerType.contains("компьютер") || lowerType.contains("computer") || lowerType.contains("mac") ||
                    lowerName.contains("imac") || lowerName.contains("mac mini") || lowerName.contains("macbook") ||
                    lowerName.contains("mac pro") || lowerName.contains("mac studio") ||
                    lowerName.contains("ipad") || lowerName.contains("iphone")
                return !isCloudHostDevice
            }

            let prioritizedDevices = myDevicesOnly.sorted { lhs, rhs in
                if lhs.isConnected != rhs.isConnected { return lhs.isConnected && !rhs.isConnected }
                return false
            }
            var uniqueDevices: [BluetoothDeviceItem] = []
            var seenAddresses = Set<String>()
            var seenNameAndIDs = Set<String>()

            for dev in prioritizedDevices {
                let normAddr = dev.address.replacingOccurrences(of: "-", with: ":").uppercased()
                let nameIdKey = "\(dev.name.lowercased())|\(dev.vendorProductIDs ?? "")"

                if normAddr != "—" && seenAddresses.contains(normAddr) {
                    if let idx = uniqueDevices.firstIndex(where: { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == normAddr }) {
                        if uniqueDevices[idx].batteryLevel == nil { uniqueDevices[idx].batteryLevel = dev.batteryLevel }
                        if uniqueDevices[idx].firmwareVersion == nil { uniqueDevices[idx].firmwareVersion = dev.firmwareVersion }
                        if uniqueDevices[idx].vendorProductIDs == nil { uniqueDevices[idx].vendorProductIDs = dev.vendorProductIDs }
                    }
                    continue
                }
                if !(dev.vendorProductIDs ?? "").isEmpty && seenNameAndIDs.contains(nameIdKey) {
                    if let idx = uniqueDevices.firstIndex(where: { "\($0.name.lowercased())|\($0.vendorProductIDs ?? "")" == nameIdKey }) {
                        if uniqueDevices[idx].batteryLevel == nil { uniqueDevices[idx].batteryLevel = dev.batteryLevel }
                        if uniqueDevices[idx].firmwareVersion == nil { uniqueDevices[idx].firmwareVersion = dev.firmwareVersion }
                    }
                    continue
                }

                if normAddr != "—" { seenAddresses.insert(normAddr) }
                if !(dev.vendorProductIDs ?? "").isEmpty { seenNameAndIDs.insert(nameIdKey) }
                uniqueDevices.append(dev)
            }

            let hasController = (IOBluetoothHostController.default() != nil)
            let finalPowered = hardwareDetected ? (hasController ? ioBtPowered : (parsed.isPoweredOn ?? false)) : false
            let finalSortedDevices = Self.sortDevices(uniqueDevices)
            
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
                if Date().timeIntervalSince(self.lastManualToggleDate) >= 2.5 && self.isPoweredOn != finalPowered { self.isPoweredOn = finalPowered }
                self.controllerAddress = finalAddress
                var mergedWithCache = finalSortedDevices
                for dev in finalSortedDevices {
                    let key = dev.address.replacingOccurrences(of: "-", with: ":").uppercased()
                    if key != "—" { self.cachedAccessories[key] = dev }
                }
                for (key, cachedDev) in self.cachedAccessories {
                    if !mergedWithCache.contains(where: { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == key }) {
                        let offlineCopy = BluetoothDeviceItem(
                            id: cachedDev.id,
                            name: cachedDev.name,
                            address: cachedDev.address,
                            isConnected: false,
                            systemIconName: cachedDev.systemIconName,
                            deviceType: cachedDev.deviceType,
                            batteryLevel: nil,
                            rssi: nil,
                            firmwareVersion: cachedDev.firmwareVersion,
                            vendorProductIDs: cachedDev.vendorProductIDs
                        )
                        mergedWithCache.append(offlineCopy)
                    }
                }
                self.devices = Self.sortDevices(mergedWithCache)
                let knownAddrs = Set(self.devices.map { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() })
                self.nearbyDevices.removeAll { knownAddrs.contains($0.address.replacingOccurrences(of: "-", with: ":").uppercased()) }
                self.persistSavedAccessories()
                self.registerDisconnectWatchers(for: self.devices)
                if !self.isPoweredOn {
                    self.stopNearbyDiscovery()
                    self.nearbyDevices = []
                } else if !self.isScanningNearby && self.nearbyRescanWorkItem == nil && self.busyDeviceIDs.isEmpty {
                    self.startNearbyDiscovery()
                }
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
                    info.vendorProductIDs = formatCleanHexIDs(vendor + ":" + product)
                }

                if let disc = props["controller_discoverable"] as? String,
                   !invalidValues.contains(disc.lowercased().trimmingCharacters(in: .whitespaces)) {
                    let dLower = disc.lowercased()
                    if dLower.contains("on") || dLower.contains("yes") || dLower.contains("вкл") {
                        info.discoverable = NSLocalizedString("bluetooth.on", value: "Включён", comment: "")
                    } else if dLower.contains("off") || dLower.contains("no") || dLower.contains("выкл") {
                        info.discoverable = NSLocalizedString("bluetooth.off", value: "Выключен", comment: "")
                    } else {
                        info.discoverable = disc
                    }
                }
                if let lmpSub = (props["controller_lmp_subversion"] ?? props["controller_lmpSubversion"]) as? String,
                   !invalidValues.contains(lmpSub.lowercased().trimmingCharacters(in: .whitespaces)) {
                    info.lmpSubversion = lmpSub
                }
                let seekKbd = (props["controller_autoSeekKeyboard"] as? String ?? "").lowercased()
                let seekPtr = (props["controller_autoSeekPointing"] as? String ?? "").lowercased()
                let kbdOn = seekKbd.contains("on") || seekKbd.contains("yes") || seekKbd.contains("вкл")
                let ptrOn = seekPtr.contains("on") || seekPtr.contains("yes") || seekPtr.contains("вкл")
                if !seekKbd.isEmpty || !seekPtr.isEmpty {
                    var parts: [String] = []
                    if kbdOn { parts.append(NSLocalizedString("bluetooth.seek_keyboard", value: "Клавиатура", comment: "")) }
                    if ptrOn { parts.append(NSLocalizedString("bluetooth.seek_pointing", value: "Мышь / Трекпад", comment: "")) }
                    info.autoSeek = parts.isEmpty
                        ? NSLocalizedString("bluetooth.off", value: "Выключен", comment: "")
                        : parts.joined(separator: ", ")
                }

                if let wake = (props["controller_wakeSupported"] ?? props["controller_supportsWake"]) as? String,
                   !invalidValues.contains(wake.lowercased().trimmingCharacters(in: .whitespaces)) {
                    let wLower = wake.lowercased()
                    if wLower.contains("yes") || wLower.contains("on") || wLower.contains("true") || wLower.contains("да") {
                        info.wakeSupported = NSLocalizedString("common.yes", value: "Да", comment: "")
                    } else if wLower.contains("no") || wLower.contains("off") || wLower.contains("false") || wLower.contains("нет") {
                        info.wakeSupported = NSLocalizedString("common.no", value: "Нет", comment: "")
                    } else {
                        info.wakeSupported = wake
                    }
                }

                let rawServices = (props["controller_supportedServices"] ?? props["controller_services"])
                if let servicesArray = rawServices as? [String], !servicesArray.isEmpty {
                    info.services = servicesArray.joined(separator: ", ")
                } else if let servicesStr = rawServices as? String,
                          !invalidValues.contains(servicesStr.lowercased().trimmingCharacters(in: .whitespaces)) {
                    var cleaned = servicesStr.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let start = cleaned.firstIndex(of: "<"), let end = cleaned.lastIndex(of: ">"), start < end {
                        let prefix = String(cleaned[..<start]).trimmingCharacters(in: .whitespaces)
                        let hexPart = prefix.lowercased().hasPrefix("0x") ? String(prefix.dropFirst(2)) : prefix
                        if let maskVal = UInt32(hexPart, radix: 16) {
                            let hi = (maskVal >> 16) & 0xFFFF
                            let lo = maskVal & 0xFFFF
                            info.servicesMask = String(format: "%04X:%04X", hi, lo)
                        }
                        cleaned = String(cleaned[cleaned.index(after: start)..<end]).trimmingCharacters(in: .whitespaces)
                    }
                    let tokens = cleaned.components(separatedBy: CharacterSet(charactersIn: ", ")).filter { !$0.isEmpty }
                    info.services = tokens.isEmpty ? cleaned : tokens.joined(separator: ", ")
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
                        let ids = (!vid.isEmpty && !pid.isEmpty) ? formatCleanHexIDs(vid + ":" + pid) : nil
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
        
        let knownBluetoothVendors: [Int] = [
            0x8087, 0x0A5C, 0x0A12, 0x0B05, 0x0489, 0x13D3, 0x05AC, 0x04CA, 0x0BDA,
            0x0E8D, 0x0CF3, 0x2357, 0x2C0A, 0x2001, 0x050D, 0x413C, 0x17EF, 0x03F0,
            0x04B4, 0x000D, 0x2B89, 0x33FA, 0x26BD, 0x7392, 0x04F2
        ]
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
                let ids = String(format: "%04X:%04X", vendorID, productID)
                let isGenericUSBName = usbName.isEmpty || usbName == "IOUSBHostDevice" || usbName == "IOUSBDevice"
                let vendorTitle = resolveBluetoothVendorName(from: ids)
                let cleanName = isGenericUSBName ? (vendorTitle.map { "\($0) Bluetooth" } ?? "USB Bluetooth Adapter") : usbName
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
        // VR / AR очки и шлемы
        let vrKeywords = ["vision pro", "quest", "oculus", "vive", "pico", "psvr", "ps vr", "valve index", "xreal", "nreal", "hololens", "varjo", "bigscreen beyond"]
        if vrKeywords.contains(where: { lowerName.contains($0) }) || lowerMinorType.contains("vr") || lowerMinorType.contains("hmd") {
            return ("visionpro", NSLocalizedString("bluetooth.type.vr", value: "VR / AR очки", comment: ""))
        }

        // Геймпады и джойстики
        let gamepadKeywords = [
            "dualsense", "dualshock", "xbox", "joy-con", "joycon", "pro controller", "nintendo",
            "8bitdo", "gamepad", "joystick", "game controller", "steam deck", "steam controller",
            "backbone", "kishi", "gamesir", "gulikit", "kingkong", "f710", "rumblepad", "stadia"
        ]
        if gamepadKeywords.contains(where: { lowerName.contains($0) }) ||
           lowerMinorType.contains("gamepad") || lowerMinorType.contains("joystick") ||
           (major == kBluetoothDeviceClassMajorPeripheral && ((minor & 0x0F) == 0x01 || (minor & 0x0F) == 0x02)) {
            return ("gamecontroller", NSLocalizedString("bluetooth.type.gamepad", value: "Геймпад / Джойстик", comment: ""))
        }

        // Смартфоны
        let phoneKeywords = [
            "iphone", "galaxy", "pixel", "xiaomi", "redmi", "poco", "oneplus", "huawei", "honor",
            "nothing phone", "xperia", "motorola", "moto ", "realme", "oppo", "vivo", "zenfone", "rog phone"
        ]
        if phoneKeywords.contains(where: { lowerName.contains($0) }) || major == kBluetoothDeviceClassMajorPhone {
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
        let mouseKeywords = [
            "mouse", "trackball", "mx master", "mx anywhere", "mx ergo", "mx vertical", "logi lift",
            "deathadder", "basilisk", "viper", "orochi", "g pro", "g305", "g604", "m720", "m650", "m590", "m350", "pebble",
            "keychron m", "kensington", "elecom", "a4tech", "rapoo"
        ]
        if lowerMinorType == "mouse" || mouseKeywords.contains(where: { lowerName.contains($0) }) ||
           (major == kBluetoothDeviceClassMajorPeripheral && (minor & 0x20) != 0) {
            let icon = lowerName.contains("magic") ? "magicmouse" : "computermouse"
            return (icon, NSLocalizedString("bluetooth.type.mouse", value: "Мышь", comment: ""))
        }
        if lowerMinorType == "trackpad" || lowerName.contains("trackpad") {
            return ("rectangle.and.hand.point.up.left", NSLocalizedString("bluetooth.type.trackpad", value: "Трекпад", comment: ""))
        }
        let keyboardKeywords = [
            "keyboard", "keychron", "mx keys", "k380", "k780", "pop keys", "nuphy", "lofree",
            "akko", "epomaker", "royal kludge", "anne pro", "leopold", "hhkb", "varmilo", "ducky", "keycap"
        ]
        if lowerMinorType == "keyboard" || keyboardKeywords.contains(where: { lowerName.contains($0) }) ||
           (major == kBluetoothDeviceClassMajorPeripheral && (minor & 0x10) != 0) {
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
        guard !isTogglingPower else { return }
        refreshTask?.cancel(); hotPlugWorkItem?.cancel(); stopNearbyDiscovery()
        lastManualToggleDate = Date(); isTogglingPower = true; isPoweredOn = enabled
        let targetVal: Int32 = enabled ? 1 : 0
        if let h = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW),
           let s = dlsym(h, "IOBluetoothPreferenceSetControllerPowerState") {
            unsafeBitCast(s, to: (@convention(c) (Int32) -> Void).self)(targetVal)
        }
        Task.detached(priority: .userInitiated) {
            if let cli = ["/opt/homebrew/bin/blueutil", "/usr/local/bin/blueutil"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                _ = Self.run("\(cli) --power \(targetVal) 2>/dev/null")
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            var currentOn = (IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON)
            if currentOn != enabled {
                let st = enabled ? 1 : 0
                let sc = """
                tell application "System Events" to tell process "ControlCenter"
                    try
                        set m to first menu bar item of menu bar 1 whose description contains "Bluetooth"
                        click m
                        delay 0.25
                        set t to first checkbox of window 1
                        if (value of t as integer) is not \(st) then click t
                        delay 0.15
                        key code 53
                    end try
                end tell
                """
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", sc]
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
                try? p.run(); p.waitUntilExit()
            }
            for _ in 0..<20 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                currentOn = (IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON)
                if currentOn == enabled { break }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lastManualToggleDate = Date()
                if self.isPoweredOn != currentOn { self.isPoweredOn = currentOn }
                self.isTogglingPower = false
                if currentOn != enabled, let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                    NSWorkspace.shared.open(url)
                } else {
                    self.scheduleHotPlugRefresh(delay: 0.6)
                }
            }
        }
    }



    func startNearbyDiscovery() {
        guard hasHardware, isPoweredOn, busyDeviceIDs.isEmpty else {
            if !isPoweredOn { stopNearbyDiscovery(); nearbyDevices = [] }
            return
        }
        nearbyRescanWorkItem?.cancel()
        nearbyRescanWorkItem = nil
        shouldAutoScanNearby = true
        if let existing = deviceInquiry {
            existing.stop(); existing.delegate = nil; deviceInquiry = nil
        }
        isScanningNearby = true
        let inquiry = IOBluetoothDeviceInquiry(delegate: self)
        inquiry?.inquiryLength = 6
        inquiry?.updateNewDeviceNames = false
        deviceInquiry = inquiry
        if (inquiry?.start() ?? kIOReturnError) != kIOReturnSuccess {
            isScanningNearby = false
            scheduleNextNearbyScan(delay: 15.0)
        }
    }

    func stopNearbyDiscovery() {
        shouldAutoScanNearby = false
        nearbyRescanWorkItem?.cancel()
        nearbyRescanWorkItem = nil
        if let inquiry = deviceInquiry {
            inquiry.stop(); inquiry.delegate = nil; deviceInquiry = nil
        }
        isScanningNearby = false
    }

    fileprivate func scheduleNextNearbyScan(delay: TimeInterval = 15.0) {
        nearbyRescanWorkItem?.cancel()
        guard shouldAutoScanNearby, hasHardware, isPoweredOn else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shouldAutoScanNearby, self.hasHardware, self.isPoweredOn else { return }
            if NSApp.isActive && self.busyDeviceIDs.isEmpty && !self.isTogglingPower {
                self.startNearbyDiscovery()
            } else {
                self.scheduleNextNearbyScan(delay: 10.0)
            }
        }
        nearbyRescanWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func pairAndConnectNearbyDevice(_ device: BluetoothDeviceItem) {
        let addr = device.address
        guard addr != "—", !busyDeviceIDs.contains(addr) else { return }
        busyDeviceIDs.insert(addr)
        let normAddr = addr.replacingOccurrences(of: "-", with: ":").uppercased()
        let hyphenAddr = normAddr.replacingOccurrences(of: ":", with: "-").lowercased()
        stopNearbyDiscovery()

        guard let btDevice = IOBluetoothDevice(addressString: normAddr) ?? IOBluetoothDevice(addressString: hyphenAddr) else {
            busyDeviceIDs.remove(addr)
            return
        }
        if btDevice.isPaired() {
            _ = btDevice.openConnection(nil, withPageTimeout: 8000, authenticationRequired: false)
        } else {
            let pair = IOBluetoothDevicePair(device: btDevice)
            activePairSession = pair
            _ = pair?.start()
            _ = btDevice.openConnection(nil, withPageTimeout: 8000, authenticationRequired: true)
        }

        Task.detached(priority: .userInitiated) {
            let blueutilPaths = ["/opt/homebrew/bin/blueutil", "/usr/local/bin/blueutil"]
            if let cli = blueutilPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                _ = Self.run("\(cli) --pair \(hyphenAddr) 2>/dev/null; \(cli) --connect \(hyphenAddr) 2>/dev/null")
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.busyDeviceIDs.remove(addr)
                self.nearbyDevices.removeAll { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == normAddr }
                let pairedItem = BluetoothDeviceItem(
                    id: normAddr, name: device.name, address: normAddr,
                    isConnected: btDevice.isConnected(), systemIconName: device.systemIconName,
                    deviceType: device.deviceType, batteryLevel: nil, rssi: device.rssi,
                    firmwareVersion: device.firmwareVersion, vendorProductIDs: device.vendorProductIDs
                )
                self.cachedAccessories[normAddr] = pairedItem
                self.persistSavedAccessories()
                self.refresh()
                self.startNearbyDiscovery()
            }
        }
    }

    func forgetDevice(_ device: BluetoothDeviceItem) {
        let addr = device.address
        let normAddr = addr.replacingOccurrences(of: "-", with: ":").uppercased()
        let hyphenAddr = normAddr.replacingOccurrences(of: ":", with: "-").lowercased()

        // 1. Удаляем из постоянного кэша, watchers и текущего списка UI
        disconnectNotifications[normAddr]?.unregister()
        disconnectNotifications.removeValue(forKey: normAddr)
        cachedAccessories.removeValue(forKey: normAddr)
        persistSavedAccessories()
        devices.removeAll { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == normAddr }

        // 2. Отключаем и снимаем системное сопряжение в macOS (IOBluetoothDevice + blueutil при наличии)
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let matchedDevice = paired.first(where: {
            ($0.addressString ?? "").replacingOccurrences(of: "-", with: ":").uppercased() == normAddr
        }) ?? IOBluetoothDevice(addressString: normAddr) ?? IOBluetoothDevice(addressString: hyphenAddr)

        if let btDevice = matchedDevice {
            if btDevice.isConnected() {
                _ = btDevice.closeConnection()
            }
            let removeSel = Selector(("remove"))
            if btDevice.responds(to: removeSel) {
                _ = btDevice.perform(removeSel)
            }
        }

        Task.detached(priority: .userInitiated) {
            let blueutilPaths = ["/opt/homebrew/bin/blueutil", "/usr/local/bin/blueutil"]
            if let cli = blueutilPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                _ = Self.run("\(cli) --disconnect \(hyphenAddr) 2>/dev/null; \(cli) --unpair \(hyphenAddr) 2>/dev/null")
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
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
        if !shouldConnect { stopNearbyDiscovery() }
        let normalizedTarget = addr.replacingOccurrences(of: "-", with: ":").uppercased()
        let hyphenAddr = normalizedTarget.replacingOccurrences(of: ":", with: "-").lowercased()

        // 1. Вызываем IOBluetoothDevice в главном RunLoop (обязательно для CoreBluetooth/IOBluetooth)
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let matchedDevice = paired.first(where: {
            ($0.addressString ?? "").replacingOccurrences(of: "-", with: ":").uppercased() == normalizedTarget
        }) ?? IOBluetoothDevice(addressString: normalizedTarget) ?? IOBluetoothDevice(addressString: hyphenAddr)

        if let btDevice = matchedDevice {
            DispatchQueue.global(qos: .userInitiated).async {
                if shouldConnect {
                    _ = btDevice.openConnection(nil, withPageTimeout: 5000, authenticationRequired: false)
                } else {
                    _ = btDevice.closeConnection()
                }
            }
        }

        // 2. Дополнительно используем blueutil (если установлен в Homebrew), т.к. на macOS 14/15 он обходит ограничения IOBluetooth
        Task.detached(priority: .userInitiated) {
            let blueutilPaths = ["/opt/homebrew/bin/blueutil", "/usr/local/bin/blueutil"]
            if let cli = blueutilPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                let flag = shouldConnect ? "--connect" : "--disconnect"
                _ = Self.run("\(cli) \(flag) \(hyphenAddr) 2>/dev/null")
            }
            try? await Task.sleep(nanoseconds: 900_000_000)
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


extension BluetoothViewModel: IOBluetoothDeviceInquiryDelegate {
    nonisolated func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
        guard let device else { return }
        let rawName = (device.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawName.isEmpty else { return }
        let addr = (device.addressString ?? "").replacingOccurrences(of: "-", with: ":").uppercased()
        guard !addr.isEmpty else { return }
        let rssiVal = Int(device.rawRSSI())
        let (icon, typeLabel) = Self.classifyByNameAndType(name: rawName, major: device.deviceClassMajor, minor: device.deviceClassMinor, minorTypeString: nil)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let alreadyMine = self.devices.contains(where: { $0.address.replacingOccurrences(of: "-", with: ":").uppercased() == addr }) || self.cachedAccessories[addr] != nil
            guard !alreadyMine else { return }
            let item = BluetoothDeviceItem(id: addr, name: rawName, address: addr, isConnected: false, systemIconName: icon, deviceType: typeLabel, batteryLevel: nil, rssi: (rssiVal != 0 && rssiVal != 127) ? rssiVal : nil, firmwareVersion: nil, vendorProductIDs: nil)
            if let idx = self.nearbyDevices.firstIndex(where: { $0.address == addr }) { self.nearbyDevices[idx] = item }
            else { self.nearbyDevices.append(item) }
        }
    }
    nonisolated func deviceInquiryDeviceNameUpdated(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32) {
        deviceInquiryDeviceFound(sender, device: device)
    }
    nonisolated func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isScanningNearby = false
            if !aborted && self.shouldAutoScanNearby && self.isPoweredOn {
                self.scheduleNextNearbyScan(delay: 15.0)
            }
        }
    }
}
