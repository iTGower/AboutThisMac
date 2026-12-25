import Foundation
import CoreAudio
import AVFoundation

// MARK: - Audio Info Model

struct AudioInfo {
    let codecName: String
    let vendorName: String
    let deviceName: String
    let layoutId: String
    let driver: String
    let codecHex: String
    let vendorHex: String
    let deviceHex: String
}

// MARK: - HCAudio Collector

final class HCAudio: @unchecked Sendable {
    static let shared = HCAudio()
    private let runCommand: (String) -> String
    
    private convenience init() {
        self.init(runCommand: run)
    }
    
    init(runCommand: @escaping (String) -> String) {
        self.runCommand = runCommand
    }
    
    func getAudioInfo() -> AudioInfo {
        computeAudioInfo()
    }
    
    // MARK: - Compute
    
    private func computeAudioInfo() -> AudioInfo {
        if isDefaultOutputAirPlay() {
            return AudioInfo(
                codecName: "AirPlay",
                vendorName: "Apple Inc.",
                deviceName: "",
                layoutId: "",
                driver: "AirPlay",
                codecHex: "",
                vendorHex: "",
                deviceHex: ""
            )
        }
        if let bluetoothInfo = computeBluetoothAudioInfo() { return bluetoothInfo }
        if let usbInfo = computeUSBAudioInfo() { return usbInfo }
        if let hdmiInfo = computeHDMIAudioInfo() { return hdmiInfo }
        
        let codecOutput = runCommand("ioreg -l -r -c IOHDACodecDevice -w 0 2>/dev/null")
        
        let nodeNames = ["HDEF", "HDAS", "ALZA", "AZAL"]
        var pciOutput = ""
        for name in nodeNames {
            let out = runCommand("ioreg -l -r -n \(name) -w 0 2>/dev/null")
            if !out.isEmpty {
                pciOutput = out
                break
            }
        }
        if pciOutput.isEmpty {
            pciOutput = runCommand("ioreg -l -r -c AppleHDAController -w 0 2>/dev/null")
        }
        
        let layoutId = parseLayoutId(from: pciOutput)
        let (pciVendor, pciDevice) = parsePciIds(from: pciOutput)
        let (deviceName, deviceHex) = lookupPciDeviceName(vendorId: pciVendor, deviceId: pciDevice)
        
        // AppleALC / SimpleHDA
        if !codecOutput.isEmpty {
            let vendorIdInt = parseVendorId(from: codecOutput)
            let (codecName, codecHex) = vendorIdInt > 0 ? lookupCodecName(vendorId: vendorIdInt) : ("", "")
            let (vendorName, vendorHex) = vendorIdInt > 0 ? lookupAudioVendorName(vendorCode: (vendorIdInt >> 16) & 0xFFFF) : ("", "")
            
            if codecName.isEmpty, vendorName.isEmpty, layoutId.isEmpty, deviceName.isEmpty {
                return computeAudioInfoFromSystemProfiler()
            }
            
            let simpleHDAOutput = runCommand("ioreg -p IOService -r -c SimpleHDA -d 1 -w 0 2>/dev/null")
            return AudioInfo(
                codecName: codecName,
                vendorName: vendorName,
                deviceName: deviceName,
                layoutId: layoutId,
                driver: simpleHDAOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "AppleALC" : "SimpleHDA",
                codecHex: codecHex,
                vendorHex: vendorHex,
                deviceHex: deviceHex
            )
        }
        // HDAUniversal
        let hdaUniversalOutput = runCommand("ioreg -p IOService -r -w 0 -l -n HDAUniversalDevice 2>/dev/null")
        if !hdaUniversalOutput.isEmpty {
            let q = "\u{22}"
            let hdaUniversalLayoutId = parseHDAUniversalEffectiveLayoutId(from: hdaUniversalOutput)
            let effectiveLayoutId = hdaUniversalLayoutId.isEmpty ? layoutId : hdaUniversalLayoutId
            var hdaCodecName = "HDAUniversal"
            var hdaVendorName = ""
            var hdaVendorHex = ""
            var hdaCodecHex = ""
            let shortNameKey = "\(q)IOAudioDeviceShortName\(q)"
            let codecIdKey = "\(q)HDAUniversalEffectiveCodecID\(q)"
            for line in hdaUniversalOutput.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if hdaCodecName == "HDAUniversal", let keyRange = trimmed.range(of: shortNameKey) {
                    let prefix = trimmed[..<keyRange.lowerBound]
                    if prefix.allSatisfy({ $0 == "|" || $0 == "+" || $0 == "-" || $0 == "o" || $0 == " " || $0 == "\t" }),
                       let eqRange = trimmed.range(of: "=") {
                        let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: q))
                        let value = trimmed[eqRange.upperBound...].trimmingCharacters(in: trimSet)
                        if !value.isEmpty { hdaCodecName = value }
                    }
                }
                if trimmed.contains(codecIdKey), let eqRange = trimmed.range(of: "=") {
                    let valueStr = trimmed[eqRange.upperBound...].trimmingCharacters(in: .whitespaces)
                    let codecId: UInt32? = valueStr.lowercased().hasPrefix("0x") ? UInt32(valueStr.dropFirst(2), radix: 16) : UInt32(valueStr)
                    if let id = codecId, id > 0 {
                        let vendorCode = (id >> 16) & 0xFFFF
                        let (vName, vHex) = lookupAudioVendorName(vendorCode: vendorCode)
                        hdaVendorName = vName
                        hdaVendorHex = vHex
                        let (_, cHex) = lookupCodecName(vendorId: id)
                        hdaCodecHex = cHex
                    }
                }
            }
            return AudioInfo(
                codecName: hdaCodecName,
                vendorName: hdaVendorName,
                deviceName: deviceName,
                layoutId: effectiveLayoutId,
                driver: "HDAUniversal",
                codecHex: hdaCodecHex,
                vendorHex: hdaVendorHex,
                deviceHex: deviceHex
            )
        }
        
        // VoodooHDA
        let voodooOutput = runCommand("ioreg -l -r -c VoodooHDADevice -w 0 2>/dev/null")
        if !voodooOutput.isEmpty {
            if let getdumpExec = getdumpPath() {
                let dumpOutput = runCommand("\(getdumpExec) 2>/dev/null")
                let vendorIdInt = parseGetdumpCodecId(from: dumpOutput)
                if vendorIdInt > 0 {
                    let (codecName, codecHex) = lookupCodecName(vendorId: vendorIdInt)
                    let (vendorName, vendorHex) = lookupAudioVendorName(vendorCode: (vendorIdInt >> 16) & 0xFFFF)
                    return AudioInfo(
                        codecName: codecName,
                        vendorName: vendorName,
                        deviceName: deviceName,
                        layoutId: layoutId,
                        driver: "VoodooHDA",
                        codecHex: codecHex,
                        vendorHex: vendorHex,
                        deviceHex: deviceHex
                    )
                }
            }
            return emptyAudioInfo
        }
        
        // Real Macs & Apple Silicon fallback
        if layoutId.isEmpty, deviceName.isEmpty {
            return computeAudioInfoFromSystemProfiler()
        }
        
        return emptyAudioInfo
    }
    // MARK: - getdump Helpers
    
    private func getdumpPath() -> String? {
        let knownPaths = ["/usr/local/bin/getdump", "/opt/local/bin/getdump"]
        for path in knownPaths {
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        let whichResult = runCommand("which getdump 2>/dev/null").trimmingCharacters(in: .whitespacesAndNewlines)
        return whichResult.isEmpty ? nil : whichResult
    }
    
    private func parseGetdumpCodecId(from output: String) -> UInt32 {
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("HDA Codec ID:") else { continue }
            let valueStr = String(t.dropFirst("HDA Codec ID:".count)).trimmingCharacters(in: .whitespaces)
            if valueStr.lowercased().hasPrefix("0x") {
                if let value = UInt32(valueStr.dropFirst(2), radix: 16) { return value }
            } else if let value = UInt32(valueStr) {
                return value
            }
        }
        return 0
    }
    
    // MARK: - System Profiler Devices (USB / HDMI / Bluetooth / Built-in)
    
    private func parseSystemProfilerDevices() -> [(name: String, props: [String: String])] {
        let output = runCommand("system_profiler SPAudioDataType 2>/dev/null")
        guard !output.isEmpty else { return [] }
        
        var devices: [(name: String, props: [String: String])] = []
        var currentName = ""
        var props: [String: String] = [:]
        
        for line in output.components(separatedBy: .newlines) {
            let leadingSpaces = line.prefix(while: { $0 == " " }).count
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            
            if leadingSpaces >= 6, trimmed.hasSuffix(":"), !trimmed.contains(": ") {
                if !currentName.isEmpty { devices.append((currentName, props)) }
                currentName = String(trimmed.dropLast())
                props = [:]
            } else if !currentName.isEmpty, let colonRange = trimmed.range(of: ": ") {
                let key = String(trimmed[trimmed.startIndex..<colonRange.lowerBound])
                let value = String(trimmed[colonRange.upperBound...])
                props[key] = value
            }
        }
        if !currentName.isEmpty { devices.append((currentName, props)) }
        return devices
    }
    
    private func lookupUSBAudioDeviceMetadata(matchingName: String) -> (vendor: String, ids: String) {
        let lowerTarget = matchingName.lowercased()
        let out = runCommand("ioreg -r -c IOUSBHostDevice -l -w 0 2>/dev/null")
        guard !out.isEmpty else { return ("", "") }

        var curName = ""
        var curVendor = ""
        var curVid: UInt16 = 0
        var curPid: UInt16 = 0

        func resolveVendor(_ vid: UInt16, rawVendor: String) -> String {
            if !rawVendor.isEmpty { return rawVendor }
            switch vid {
            case 0x041E: return "Creative Technology Ltd"
            case 0x31B2: return "KTMicro"
            case 0x0D8C: return "C-Media Electronics"
            case 0x1235: return "Focusrite Audio Engineering"
            case 0x1397: return "Behringer"
            case 0x0499: return "Yamaha / Steinberg"
            case 0x2972: return "FiiO Electronics"
            case 0x2708: return "Audient"
            case 0x07FD: return "MOTU"
            case 0x2A39: return "RME Audio"
            case 0x0BDA: return "Realtek Semiconductor"
            case 0x05AC: return "Apple Inc."
            case 0x046D: return "Logitech"
            case 0x0951, 0x03F0: return "HyperX / HP"
            case 0x1532: return "Razer"
            case 0x1038: return "SteelSeries"
            case 0x1395: return "Sennheiser"
            case 0x0B05: return "ASUS"
            default: return ""
            }
        }

        func checkCandidate() -> (vendor: String, ids: String)? {
            guard curVid > 0, curPid > 0 else { return nil }
            let ids = String(format: "%04X:%04X", curVid, curPid)
            let vName = resolveVendor(curVid, rawVendor: curVendor)
            if !curName.isEmpty && (lowerTarget.contains(curName.lowercased()) || curName.lowercased().contains(lowerTarget)) {
                return (vName, ids)
            }
            if lowerTarget.contains("sound blaster") && curVid == 0x041E { return (vName, ids) }
            if lowerTarget.contains("ktmicro") && curVid == 0x31B2 { return (vName, ids) }
            if lowerTarget.contains("focusrite") && curVid == 0x1235 { return (vName, ids) }
            if lowerTarget.contains("realtek") && curVid == 0x0BDA { return (vName, ids) }
            return nil
        }

        for line in out.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("+-o ") {
                if let hit = checkCandidate() { return hit }
                curName = ""; curVendor = ""; curVid = 0; curPid = 0
            } else if t.contains("\"USB Product Name\" =") || t.contains("\"kUSBProductString\" =") {
                curName = t.components(separatedBy: "=").last?.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\""))) ?? ""
            } else if t.contains("\"USB Vendor Name\" =") || t.contains("\"kUSBVendorString\" =") {
                curVendor = t.components(separatedBy: "=").last?.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\""))) ?? ""
            } else if t.contains("\"idVendor\" =") {
                let raw = t.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? ""
                curVid = UInt16(raw) ?? 0
            } else if t.contains("\"idProduct\" =") {
                let raw = t.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? ""
                curPid = UInt16(raw) ?? 0
            }
        }
        if let hit = checkCandidate() { return hit }
        return ("", "")
    }

    private func computeUSBAudioInfo() -> AudioInfo? {
        for (name, props) in parseSystemProfilerDevices() {
            let isDefault = (props["Default Output Device"] ?? "").lowercased() == "yes"
            let transport = (props["Transport"] ?? "").trimmingCharacters(in: .whitespaces)
            guard isDefault, transport.lowercased() == "usb" else { continue }
            
            let spManufacturer = (props["Manufacturer"] ?? "").trimmingCharacters(in: .whitespaces)
            let outputSource = (props["Output Source"] ?? "").trimmingCharacters(in: .whitespaces)
            let outputName = outputSource.isEmpty ? name : outputSource
            let usbMeta = lookupUSBAudioDeviceMetadata(matchingName: name)
            let manufacturer = spManufacturer.isEmpty ? usbMeta.vendor : spManufacturer
            
            if name.localizedCaseInsensitiveContains("eqmac") || outputName.localizedCaseInsensitiveContains("eqmac") || manufacturer.localizedCaseInsensitiveContains("bitgapp") {
                return computeEqMacAudioInfo(deviceName: outputName, manufacturer: manufacturer)
            }
            return AudioInfo(codecName: name, vendorName: manufacturer, deviceName: usbMeta.ids, layoutId: "", driver: "USB", codecHex: "", vendorHex: "", deviceHex: usbMeta.ids)
        }
        return nil
    }
    
    private func computeEqMacAudioInfo(deviceName: String, manufacturer: String) -> AudioInfo {
        let codecOutput = runCommand("ioreg -l -r -c IOHDACodecDevice -w 0 2>/dev/null")
        let codecId = parseVendorId(from: codecOutput)
        let (codecName, codecHex) = codecId > 0 ? lookupCodecName(vendorId: codecId) : ("", "")
        
        var layoutId = parseLayoutId(from: codecOutput)
        if layoutId.isEmpty {
            for name in ["HDEF", "HDAS", "ALZA", "AZAL"] {
                let controllerOutput = runCommand("ioreg -l -r -n \(name) -w 0 2>/dev/null")
                if !controllerOutput.isEmpty {
                    layoutId = parseLayoutId(from: controllerOutput)
                    if !layoutId.isEmpty { break }
                }
            }
        }
        return AudioInfo(codecName: codecName, vendorName: manufacturer, deviceName: deviceName, layoutId: layoutId, driver: "eqMac", codecHex: codecHex, vendorHex: "", deviceHex: "")
    }
    
    private func detectGPUAudioCodecInfo() -> (codecName: String, codecHex: String, gpuPciHex: String)? {
        let codecOut = runCommand("ioreg -l -r -c IOHDACodecDevice -w 0 2>/dev/null")
        guard !codecOut.isEmpty else { return nil }
        for line in codecOut.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.contains("\"IOHDACodecVendorID\" ="), let eq = t.range(of: "=") {
                let raw = t[eq.upperBound...].trimmingCharacters(in: .whitespaces)
                let val: UInt32? = raw.lowercased().hasPrefix("0x") ? UInt32(raw.dropFirst(2), radix: 16) : UInt32(raw)
                if let id = val, id > 0 {
                    let vendor = (id >> 16) & 0xFFFF
                    if vendor == 0x10DE || vendor == 0x1002 || vendor == 0x8086 {
                        let (cName, cHex) = lookupCodecName(vendorId: id)
                        let gpuPci = detectGPUAudioPciIds(targetVendor: UInt16(vendor))
                        return (cName, cHex, gpuPci)
                    }
                }
            }
        }
        return nil
    }

    private func detectGPUAudioPciIds(targetVendor: UInt16) -> String {
        let pciOut = runCommand("ioreg -p IODeviceTree -l -w 0 2>/dev/null")
        guard !pciOut.isEmpty else { return "" }
        var curVid: UInt16 = 0
        var curDid: UInt16 = 0
        var isAudioClass = false
        for line in pciOut.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("+-o ") {
                if curVid == targetVendor && isAudioClass && curDid > 0 {
                    return String(format: "%04X:%04X", curVid, curDid)
                }
                curVid = 0; curDid = 0; isAudioClass = false
            } else if t.contains("\"vendor-id\" = <"), let lt = t.range(of: "<"), let gt = t.range(of: ">") {
                let hex = String(t[lt.upperBound..<gt.lowerBound]).replacingOccurrences(of: " ", with: "")
                if hex.count >= 4, let b0 = UInt16(hex.prefix(2), radix: 16), let b1 = UInt16(hex.dropFirst(2).prefix(2), radix: 16) {
                    curVid = b0 | (b1 << 8)
                }
            } else if t.contains("\"device-id\" = <"), let lt = t.range(of: "<"), let gt = t.range(of: ">") {
                let hex = String(t[lt.upperBound..<gt.lowerBound]).replacingOccurrences(of: " ", with: "")
                if hex.count >= 4, let b0 = UInt16(hex.prefix(2), radix: 16), let b1 = UInt16(hex.dropFirst(2).prefix(2), radix: 16) {
                    curDid = b0 | (b1 << 8)
                }
            } else if t.contains("\"class-code\" = <030400") || t.contains("\"class-code\" = <010400") {
                isAudioClass = true
            }
        }
        if curVid == targetVendor && isAudioClass && curDid > 0 {
            return String(format: "%04X:%04X", curVid, curDid)
        }
        return ""
    }

    private func computeHDMIAudioInfo() -> AudioInfo? {
        for (name, props) in parseSystemProfilerDevices() {
            let isDefault = (props["Default Output Device"] ?? "").lowercased() == "yes"
            guard isDefault else { continue }
            let transportLower = (props["Transport"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            let outputSource = (props["Output Source"] ?? "").trimmingCharacters(in: .whitespaces)
            let combinedLower = "\(name) \(outputSource)".lowercased()

            let isExplicitDisplayTransport = transportLower == "hdmi" || transportLower == "displayport"
            let isGpuLineOrDigitalOut = (transportLower == "built-in" || transportLower == "pci" || transportLower.isEmpty) &&
                (combinedLower.contains("line out") || combinedLower.contains("линейный выход") ||
                 combinedLower.contains("digital out") || combinedLower.contains("цифровой выход") ||
                 combinedLower.contains("hdmi") || combinedLower.contains("displayport"))

            let gpuCodec = detectGPUAudioCodecInfo()
            guard isExplicitDisplayTransport || (isGpuLineOrDigitalOut && gpuCodec != nil) else { continue }

            let gpuName = HCGPU.shared.getGPU()
            let rawProduct = (outputSource.isEmpty || outputSource.lowercased() == "default") ? name : outputSource
            let productName: String = {
                if let gc = gpuCodec, !gc.codecName.isEmpty {
                    return "\(gc.codecName) (\(rawProduct))"
                }
                return rawProduct
            }()
            let driverName = transportLower == "displayport" ? "DisplayPort" : "HDMI"

            return AudioInfo(
                codecName: productName,
                vendorName: gpuName,
                deviceName: gpuCodec?.gpuPciHex ?? "",
                layoutId: "",
                driver: driverName,
                codecHex: gpuCodec?.codecHex ?? "",
                vendorHex: "",
                deviceHex: gpuCodec?.gpuPciHex ?? ""
            )
        }
        return nil
    }
    
    private func computeBluetoothAudioInfo() -> AudioInfo? {
        for (name, props) in parseSystemProfilerDevices() {
            let isDefault = (props["Default Output Device"] ?? "").lowercased() == "yes"
            let transport = (props["Transport"] ?? "").trimmingCharacters(in: .whitespaces)
            guard isDefault, transport.lowercased() == "bluetooth" else { continue }
            
            let manufacturer = (props["Manufacturer"] ?? "").trimmingCharacters(in: .whitespaces)
            let finalManufacturer = manufacturer.isEmpty ? "Wireless Audio Protocol" : manufacturer
            return AudioInfo(codecName: name, vendorName: finalManufacturer, deviceName: "Bluetooth Interface", layoutId: "—", driver: "Bluetooth", codecHex: "", vendorHex: "", deviceHex: "")
        }
        return nil
    }
    
    private func computeAudioInfoFromSystemProfiler() -> AudioInfo {
        for (name, props) in parseSystemProfilerDevices() {
            let isDefault = (props["Default Output Device"] ?? "").lowercased() == "yes"
            guard isDefault else { continue }
            
            let transport = (props["Transport"] ?? "Built-in").trimmingCharacters(in: .whitespaces)
            let manufacturer = (props["Manufacturer"] ?? "").trimmingCharacters(in: .whitespaces)
            let outputSource = (props["Output Source"] ?? "").trimmingCharacters(in: .whitespaces)
            
            let isAirPlay = transport.lowercased() == "airplay"
            var finalName = (outputSource.isEmpty || outputSource.lowercased() == "default" || outputSource.lowercased() == "airplay") ? name : outputSource
            
            if isAirPlay, finalName.lowercased() == "airplay" {
                let airplayName = getDefaultOutputCoreAudioName()
                if !airplayName.isEmpty { finalName = airplayName }
            }
            let finalVendor = manufacturer.isEmpty ? "Apple Inc." : manufacturer
            
            return AudioInfo(
                codecName: finalName,
                vendorName: finalVendor,
                deviceName: isAirPlay ? "" : name,
                layoutId: "",
                driver: transport.isEmpty ? "Built-in" : transport,
                codecHex: "",
                vendorHex: "",
                deviceHex: ""
            )
        }
        return emptyAudioInfo
    }
    
    private func getDefaultOutputCoreAudioName() -> String {
        let out = runCommand("defaults read com.apple.airplay 2>/dev/null | grep -iE 'name|device' | head -n 5")
        if let line = out.components(separatedBy: .newlines).first(where: { $0.contains("=") }),
           let eq = line.range(of: "=") {
            let q = "\u{22}"
            let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\(q);"))
            let val = String(line[eq.upperBound...]).trimmingCharacters(in: trimSet)
            if !val.isEmpty, val.lowercased() != "airplay" {
                return val
            }
        }
        return ""
    }
    
    private func isDefaultOutputAirPlay() -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return false }

        var transport: UInt32 = 0
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        var tAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &tAddress, 0, nil, &tSize, &transport) == noErr {
            if transport == kAudioDeviceTransportTypeAirPlay { return true }
        }

        // На случай, если телевизор по AirPlay идет как Virtual-транспорт с именем "AirPlay"
        var cfName: Unmanaged<CFString>?
        var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(deviceID, &nAddress, 0, nil, &nSize, &cfName) == noErr,
           let devName = cfName?.takeRetainedValue() as String? {
            return devName.lowercased().contains("airplay")
        }
        return false
    }

    private var emptyAudioInfo: AudioInfo {
        AudioInfo(codecName: "", vendorName: "", deviceName: "", layoutId: "", driver: "", codecHex: "", vendorHex: "", deviceHex: "")
    }
    
    // MARK: - Parsers & Lookups
    
    private func parseVendorId(from output: String) -> UInt32 {
        let q = "\u{22}"
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.contains("\(q)IOHDACodecVendorID\(q)"), let eqRange = t.range(of: "=") else { continue }
            let valueStr = String(t[eqRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if let value = UInt32(valueStr) { return value }
        }
        return 0
    }
    
    private func parseLayoutId(from output: String) -> String {
        if let id = parseLayoutIdForKey("alc-layout-id", from: output), !id.isEmpty { return id }
        return parseLayoutIdForKey("layout-id", from: output) ?? ""
    }
    
    private func parseLayoutIdForKey(_ key: String, from output: String) -> String? {
        let q = "\u{22}"
        let searchKey = "\(q)\(key)\(q)"
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard let keyRange = t.range(of: searchKey) else { continue }
            let property = t[keyRange.upperBound...]
            guard let eqRange = property.range(of: "=") else { continue }
            let value = property[eqRange.upperBound...].trimmingCharacters(in: .whitespaces)
            if let open = value.firstIndex(of: "<"), let close = value.firstIndex(of: ">"), close > open {
                let hex = String(value[value.index(after: open)..<close])
                if hex.count >= 2, let byte = UInt32(String(hex.prefix(2)), radix: 16), byte > 0 { return "\(byte)" }
            }
            let digits = value.prefix(while: { $0.isNumber })
            if let id = UInt32(String(digits)), id > 0 { return "\(id)" }
        }
        return nil
    }
    
    private func parseHDAUniversalEffectiveLayoutId(from output: String) -> String {
        let q = "\u{22}"
        let key = "\(q)HDAUniversalEffectiveLayoutID\(q)"
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.contains(key), let eqRange = t.range(of: "=") else { continue }
            let rawValue = String(t[eqRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if let value = UInt32(rawValue), value > 0 { return "\(value)" }
        }
        return ""
    }
    
    private func parsePciIds(from output: String) -> (UInt32, UInt32) {
        let q = "\u{22}"
        var vendorId: UInt32 = 0
        var deviceId: UInt32 = 0
        for line in output.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.contains("\(q)vendor-id\(q)"), let v = parseLeUInt16DataProp(t) { vendorId = v }
            else if t.contains("\(q)device-id\(q)"), let d = parseLeUInt16DataProp(t) { deviceId = d }
        }
        return (vendorId, deviceId)
    }
    
    private func parseLeUInt16DataProp(_ line: String) -> UInt32? {
        guard let open = line.firstIndex(of: "<"), let close = line.firstIndex(of: ">"), close > open else { return nil }
        let hex = String(line[line.index(after: open)..<close])
        guard hex.count >= 4, let byte0 = UInt32(String(hex.prefix(2)), radix: 16), let byte1 = UInt32(String(hex.dropFirst(2).prefix(2)), radix: 16) else { return nil }
        return byte0 | (byte1 << 8)
    }
    
    private func lookupCodecName(vendorId: UInt32) -> (name: String, hex: String) {
        let vendor = (vendorId >> 16) & 0xFFFF
        let model = vendorId & 0xFFFF
        let hex = String(format: "%04X:%04X", vendor, model)
        switch vendor {
        case 0x10EC:
            switch model {
            case 0x1220: return ("Realtek ALC1220", hex)
            case 0x1168: return ("Realtek ALC1220-VB", hex)
            case 0x1200: return ("Realtek ALC1200", hex)
            case 0x0B00: return ("Realtek ALC1150", hex)
            case 0x0897: return ("Realtek ALC897", hex)
            case 0x0892: return ("Realtek ALC892", hex)
            case 0x0887: return ("Realtek ALC887", hex)
            case 0x0888: return ("Realtek ALC888", hex)
            case 0x0298: return ("Realtek ALC298", hex)
            case 0x0295: return ("Realtek ALC295", hex)
            case 0x0285: return ("Realtek ALC285", hex)
            case 0x0269: return ("Realtek ALC269", hex)
            case 0x0257: return ("Realtek ALC257", hex)
            case 0x0256: return ("Realtek ALC256", hex)
            case 0x0255: return ("Realtek ALC255", hex)
            default: return ("Realtek ALC\(String(format: "%X", model))", hex)
            }
case 0x8086: return ("Intel Display Audio (\(String(format: "%04X", model)))", hex)
case 0x10DE: return ("NVIDIA HDMI/DP Audio (\(String(format: "%04X", model)))", hex)
case 0x1002: return ("AMD HDMI/DP Audio (\(String(format: "%04X", model)))", hex)
case 0x1106: return ("VIA VT\(String(format: "%X", model))", hex)
case 0x14F1: return ("Conexant CX\(String(format: "%X", model))", hex)
case 0x1013: return ("Cirrus Logic CS\(String(format: "%X", model))", hex)
case 0x111D: return ("IDT 92HD\(String(format: "%X", model))", hex)
case 0x11D4: return ("Analog Devices AD\(String(format: "%X", model))", hex)
default: return (hex, "")
}
}
private func lookupAudioVendorName(vendorCode: UInt32) -> (name: String, hex: String) {
let hex = String(format: "%04X", vendorCode)
switch vendorCode {
case 0x10EC: return ("Realtek Semiconductor Co., Ltd.", hex)
case 0x8086: return ("Intel Corporation", hex)
case 0x10DE: return ("NVIDIA Corporation", hex)
case 0x1002: return ("Advanced Micro Devices, Inc.", hex)
case 0x1106: return ("VIA Technologies, Inc.", hex)
case 0x14F1: return ("Conexant Systems, LLC", hex)
case 0x1013: return ("Cirrus Logic, Inc.", hex)
case 0x111D: return ("IDT", hex)
case 0x11D4: return ("Analog Devices, Inc.", hex)
default: return (hex, "")
}
}
    
    private func lookupPciDeviceName(vendorId: UInt32, deviceId: UInt32) -> (name: String, hex: String) {
        guard vendorId > 0 || deviceId > 0 else { return ("", "") }
        let hex = String(format: "%04X:%04X", vendorId, deviceId)
        let deviceDesc: String? = switch (vendorId, deviceId) {
        case (0x8086, 0x27D8): "NM10/ICH7 HD Audio"
        case (0x8086, 0x284B): "82801H (ICH8) HD Audio"
        case (0x8086, 0x293E), (0x8086, 0x293F): "82801I (ICH9) HD Audio"
        case (0x8086, 0x3B56), (0x8086, 0x3B57): "5 Series/3400 Series PCH HD Audio"
        case (0x8086, 0x1C20): "6 Series/C200 Series PCH HD Audio"
        case (0x8086, 0x1D20): "C600/X79 Series PCH HD Audio"
        case (0x8086, 0x1E20): "7 Series/C210 Series PCH HD Audio"
        case (0x8086, 0x8C20), (0x8086, 0x8C21): "8 Series/C220 Series PCH HD Audio"
        case (0x8086, 0x8CA0): "9 Series PCH HD Audio"
        case (0x8086, 0x8D20): "C610/X99 Series PCH HD Audio"
        case (0x8086, 0x9C20), (0x8086, 0x9C21): "8 Series HD Audio"
        case (0x8086, 0x9CA0): "Wildcat Point-LP HD Audio"
        case (0x8086, 0x9D70): "Sunrise Point HD Audio"
        case (0x8086, 0x9D71): "Sunrise Point-LP HD Audio"
        case (0x8086, 0xA170): "100 Series/C230 Series PCH HD Audio"
        case (0x8086, 0xA171): "CM238 PCH HD Audio"
        case (0x8086, 0xA1F0): "Lewisburg PCH HD Audio"
        case (0x8086, 0xA2F0): "200 Series PCH HD Audio"
        case (0x8086, 0xA348): "Cannon Lake PCH cAVS"
        case (0x8086, 0x9DC8): "Cannon Point-LP HD Audio"
        case (0x8086, 0x02C8): "Comet Lake PCH-LP cAVS"
        case (0x8086, 0x06C8): "Comet Lake PCH cAVS"
        case (0x8086, 0x0043): "Comet Lake-H PCH cAVS"
        case (0x8086, 0x34C8): "Ice Lake-LP HD Audio"
        case (0x8086, 0xA0C8): "Tiger Lake-LP Smart Sound Technology"
        case (0x8086, 0x43C8): "Tiger Lake-H HD Audio"
        case (0x8086, 0x4B55): "Elkhart Lake HD Audio"
        case (0x8086, 0x4DC8): "Jasper Lake HD Audio"
        case (0x8086, 0x51C8): "Alder Lake PCH-H HD Audio"
        case (0x8086, 0x51C9): "Alder Lake-N PCH HD Audio"
        case (0x8086, 0x54C8): "Alder Lake-P/M HD Audio"
        case (0x8086, 0x7A50): "Raptor Lake-S/HX cAVS"
        case (0x8086, 0x51CA): "Raptor Lake-P HD Audio"
        case (0x8086, 0x7AD0): "Alder Lake PCH-P HD Audio"
        case (0x8086, 0x7E28): "Meteor Lake-P HD Audio"
        case (0x8086, 0xF0C8): "500 Series PCH High Definition"
        case (0x10DE, _) where deviceId >= 0x0BE2 && deviceId <= 0x0BEF: "GT 2xx HDMI Audio"
        case (0x10DE, _): "HD Audio Controller"
        case (0x1002, 0x1308): "FCH HD Audio"
        case (0x1002, 0x157A): "Bristol Ridge HD Audio"
        case (0x1002, 0x15DE): "Raven/Raven2 HD Audio"
        case (0x1002, 0x1637): "Renoir Radeon HD Audio"
        case (0x1002, 0x1638): "Cezanne Radeon HD Audio"
        case (0x1022, 0x1487), (0x1022, 0x15E3): "AMD Starship/Matisse HD Audio"
        case (0x1022, 0x1640): "AMD Rembrandt/Raphael HD Audio"
        case (0x8086, 0x7F50): "Intel 800 Series HD Audio"
        case (0x1002, _): "HD Audio Controller"
        default: nil
        }
        let vendorName = switch vendorId {
        case 0x8086: "Intel"
        case 0x10DE: "NVIDIA"
        case 0x1002, 0x1022: "AMD"
        default: String(format: "%04X", vendorId)
        }
        if let desc = deviceDesc { return ("\(vendorName) \(desc)", hex) }
        return ("\(vendorName) \(String(format: "%04X", deviceId))", hex)
    }
}

