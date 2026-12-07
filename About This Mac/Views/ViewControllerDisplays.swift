//
//  ViewControllerDisplays.swift
//  About This Mac
//
//  Created by iTGemini on 06.12.2026.
//

import Foundation
import AppKit
import SwiftUI
import IOKit

struct DisplayDetailItem: Identifiable {
    let id = UUID()
    let key: String
    let value: String
}

struct DisplayInfo: Identifiable {
    let id = UUID()
    let name: String
    let resolution: String
    let refreshRate: String
    let image: NSImage
    let detailedInfo: [DisplayDetailItem]
    let gpuInfo: [DisplayDetailItem]
}

// MARK: - View Model

@MainActor
enum DisplaysViewModel {
    
    static func buildDisplayList() -> [DisplayInfo] {
        let screens = NSScreen.screens
        let hasBuiltIn = screens.contains { screen in
            if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                return CGDisplayIsBuiltin(id) == 1
            }
            return false
        }
        
        let rawProfilerText = HCDisplay.shared.getDispInfo()
        let fullGraphicsText = HardwareCollector.shared.getCachedFileContent(InitGlobVar.scrFilePath) ?? ""
        let gpuDetails = parseGPUDetails(from: fullGraphicsText)
        
        var result: [DisplayInfo] = []
        
        for (index, screen) in screens.enumerated() {
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                continue
            }
            let rawName = screen.localizedName
            var name = rawName
            let lowerName = name.lowercased()
            
            if lowerName.contains("sidecar") || lowerName.contains("ipad") {
                name = "Sidecar Display"
            }
            
            var width = Int(screen.frame.width)
            var height = Int(screen.frame.height)
            var refreshString = "60 Hz"
            
            if let mode = CGDisplayCopyDisplayMode(displayID) {
                let scale = screen.backingScaleFactor
                width = Int(Double(mode.pixelWidth) / scale)
                height = Int(Double(mode.pixelHeight) / scale)
                if mode.refreshRate > 0 {
                    refreshString = String(format: "%.0f Hz", mode.refreshRate)
                }
            }
            let resolutionString = "\(width) x \(height)"
            
            let finalImage = displayImage(
                for: name,
                rawName: rawName,
                index: index,
                hasBuiltIn: hasBuiltIn
            )
            
            var details = parseDetails(for: name, from: rawProfilerText)
            
            let extraDetails = getHiddenHardwareDetails(
                for: displayID,
                screen: screen,
                isSidecar: name == "Sidecar Display",
                hasProfilerData: !details.isEmpty
            )
            details.append(contentsOf: extraDetails)
            
            result.append(DisplayInfo(
                name: name,
                resolution: resolutionString,
                refreshRate: refreshString,
                image: finalImage,
                detailedInfo: details,
                gpuInfo: gpuDetails
            ))
        }
        
        return result
    }
    // MARK: - Hidden Hardware & Universal IOKit Details
    
    private struct UniversalDisplayLinkInfo {
        var transport: String?
        var maxColorDepth: String?
        var vrrSupport: String?
        var manufactureDate: String?
    }
    
    private static func getHiddenHardwareDetails(
        for displayID: CGDirectDisplayID,
        screen: NSScreen,
        isSidecar: Bool,
        hasProfilerData: Bool
    ) -> [DisplayDetailItem] {
        var extra: [DisplayDetailItem] = []
        
        if isSidecar && !hasProfilerData {
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.connection_type", comment: ""),
                value: "AirPlay (Sidecar)"
            ))
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.virtual_device", comment: ""),
                value: NSLocalizedString("display.val.yes", comment: "")
            ))
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.online", comment: ""),
                value: NSLocalizedString("display.val.yes", comment: "")
            ))
        }
        
        let sizeMM = CGDisplayScreenSize(displayID)
        if sizeMM.width > 0 && sizeMM.height > 0 {
            let diagInches = hypot(sizeMM.width, sizeMM.height) / 25.4
            let pxW = Double(CGDisplayPixelsWide(displayID)) * screen.backingScaleFactor
            let pxH = Double(CGDisplayPixelsHigh(displayID)) * screen.backingScaleFactor
            let ppi = hypot(pxW, pxH) / diagInches
            
            let mmUnit = NSLocalizedString("display.val.mm", comment: "")
            let sizeValue = String(format: "%.0f × %.0f %@ (%.1f\", %.0f PPI)", sizeMM.width, sizeMM.height, mmUnit, diagInches, ppi)
            
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.physical_size", comment: ""),
                value: sizeValue
            ))
        }
        let colorSpace = CGDisplayCopyColorSpace(displayID)
        if let profileName = colorSpace.name as String? {
            let cleanProfile = profileName
                .replacingOccurrences(of: "kCGColorSpace", with: "")
                .replacingOccurrences(of: "DisplayP3", with: "Display P3")
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.color_profile", comment: ""),
                value: cleanProfile
            ))
        }
        
        let maxEDR = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
        if maxEDR > 1.0 {
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.edr_headroom", comment: ""),
                value: String(format: "%.1fx (HDR)", maxEDR)
            ))
        }
        
        let vendorID = CGDisplayVendorNumber(displayID)
        let modelID = CGDisplayModelNumber(displayID)
        if vendorID != 0 || modelID != 0 {
            extra.append(DisplayDetailItem(
                key: NSLocalizedString("display.key.edid_ids", comment: ""),
                value: String(format: "0x%04X / 0x%04X", vendorID, modelID)
            ))
        }
        
        if !isSidecar {
            let linkInfo = getUniversalDisplayLinkDetails(for: displayID)
            
            if let transport = linkInfo.transport {
                extra.append(DisplayDetailItem(
                    key: NSLocalizedString("display.key.transport", comment: ""),
                    value: transport
                ))
            }
            if let maxColor = linkInfo.maxColorDepth {
                extra.append(DisplayDetailItem(
                    key: NSLocalizedString("display.key.color_depth", comment: ""),
                    value: maxColor
                ))
            }
            if let vrrInfo = linkInfo.vrrSupport {
                extra.append(DisplayDetailItem(
                    key: NSLocalizedString("display.key.vrr", comment: ""),
                    value: vrrInfo
                ))
            }
            if let mfgDate = linkInfo.manufactureDate {
                extra.append(DisplayDetailItem(
                    key: NSLocalizedString("display.key.manufactured", comment: ""),
                    value: mfgDate
                ))
            }
        }
        
        return extra
    }
    private static func getUniversalDisplayLinkDetails(for displayID: CGDirectDisplayID) -> UniversalDisplayLinkInfo {
        let targetVendor = Int(CGDisplayVendorNumber(displayID))
        let targetModel = Int(CGDisplayModelNumber(displayID))
        let targetSerial = Int(CGDisplaySerialNumber(displayID))
        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
        
        if let siliconInfo = queryAppleSiliconFramebuffer(
            vendor: targetVendor, model: targetModel, serial: targetSerial, isBuiltIn: isBuiltIn
        ) {
            return siliconInfo
        }
        
        return queryIntelDisplayConnect(
            vendor: targetVendor, model: targetModel, serial: targetSerial, isBuiltIn: isBuiltIn
        )
    }
    
    private static func queryAppleSiliconFramebuffer(
        vendor: Int, model: Int, serial: Int, isBuiltIn: Bool
    ) -> UniversalDisplayLinkInfo? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOMobileFramebufferShim")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        
        var fallbackMatch: UniversalDisplayLinkInfo?
        var service = IOIteratorNext(iterator)
        
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            
            var propertiesRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propertiesRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }
            
            let attrs = props["DisplayAttributes"] as? [String: Any]
            let productAttrs = attrs?["ProductAttributes"] as? [String: Any]
            let transportDict = props["Transport"] as? [String: Any]
            let downstream = (transportDict?["Downstream"] as? String) ?? ""
            
            let fbVendor = (productAttrs?["LegacyManufacturerID"] as? Int) ?? (props["DisplayVendorID"] as? Int)
            let fbModel = (productAttrs?["ProductID"] as? Int) ?? (props["DisplayProductID"] as? Int)
            let fbSerial = (productAttrs?["SerialNumber"] as? Int) ?? 0
            
            let isBuiltInMatch = isBuiltIn && (
                (props["IOMFBBuiltIn"] as? Bool == true) ||
                downstream.uppercased() == "EDP" ||
                downstream.uppercased() == "MIPI"
            )
            let isExternalMatch = !isBuiltIn && (fbVendor == vendor && fbModel == model)
            
            guard isBuiltInMatch || isExternalMatch else { continue }
            
            var info = UniversalDisplayLinkInfo()
            
            if isBuiltIn {
                info.transport = downstream.isEmpty ? "eDP (Internal)" : "\(downstream) (Internal)"
            } else if !downstream.isEmpty {
                let upstream = (transportDict?["Upstream"] as? String) ?? ""
                switch downstream.uppercased() {
                case "HDMI":
                    info.transport = upstream.uppercased() == "DP" ? "HDMI (DP-to-HDMI)" : "HDMI"
                case "DP":
                    info.transport = "DisplayPort / USB-C"
                default:
                    info.transport = downstream
                }
            }
            
            if let colorElements = props["ColorElements"] as? [[String: Any]], !colorElements.isEmpty {
                let maxDepth = colorElements.compactMap { $0["Depth"] as? Int }.max() ?? 8
                let encodings = Set(colorElements.compactMap { $0["PixelEncoding"] as? Int })
                var names: [String] = []
                if encodings.contains(0) { names.append("RGB") }
                if !encodings.intersection([1, 2, 3, 6]).isEmpty { names.append("YCbCr") }
                let encStr = names.isEmpty ? "" : " (\(names.joined(separator: " / ")))"
                info.maxColorDepth = "Up to \(maxDepth)-bit\(encStr)"
            }
            
            if let supportsVRR = attrs?["SupportsVariableRefreshRate"] as? Bool {
                let yesStr = NSLocalizedString("display.val.yes", comment: "")
                let noStr = NSLocalizedString("display.val.no", comment: "")
                if supportsVRR,
                   let minHz = attrs?["MinimumRefreshRate"] as? Int,
                   let maxHz = attrs?["MaximumRefreshRate"] as? Int,
                   minHz > 0, maxHz > 0 {
                    info.vrrSupport = "\(yesStr) (\(minHz)–\(maxHz) Hz)"
                } else {
                    info.vrrSupport = supportsVRR ? yesStr : noStr
                }
            }
            
            if let year = productAttrs?["YearOfManufacture"] as? Int, year > 1990 {
                if let week = productAttrs?["WeekOfManufacture"] as? Int, week > 0 {
                    let wk = NSLocalizedString("display.val.week_short", comment: "")
                    info.manufactureDate = "\(year) (\(wk) \(week))"
                } else {
                    info.manufactureDate = "\(year)"
                }
            }
            
            if isBuiltInMatch || (serial != 0 && fbSerial == serial) {
                return info
            }
            fallbackMatch = info
        }
        
        return fallbackMatch
    }
    private static func queryIntelDisplayConnect(
        vendor: Int, model: Int, serial: Int, isBuiltIn: Bool
    ) -> UniversalDisplayLinkInfo {
        var info = UniversalDisplayLinkInfo()
        if isBuiltIn { info.transport = "eDP / LVDS (Internal)" }
        
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IODisplayConnect")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return info
        }
        defer { IOObjectRelease(iterator) }
        
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            
            var propertiesRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propertiesRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }
            
            let fbVendor = props["DisplayVendorID"] as? Int
            let fbModel = props["DisplayProductID"] as? Int
            let fbSerial = (props["DisplaySerialNumber"] as? Int) ?? 0
            
            guard fbVendor == vendor && fbModel == model else { continue }
            
            if let year = props["DisplayYearManufacture"] as? Int, year > 1990 {
                if let week = props["DisplayWeekManufacture"] as? Int, week > 0 {
                    let wk = NSLocalizedString("display.val.week_short", comment: "")
                    info.manufactureDate = "\(year) (\(wk) \(week))"
                } else {
                    info.manufactureDate = "\(year)"
                }
            }
            
            if serial == 0 || fbSerial == serial {
                return info
            }
        }
        
        return info
    }
    
    // MARK: - System Profiler Parsers
    
    private static func parseDetails(for displayName: String, from rawText: String) -> [DisplayDetailItem] {
        let lines = rawText.components(separatedBy: .newlines)
        var capturing = false
        var details: [DisplayDetailItem] = []
        let target = displayName.lowercased()
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            
            if trimmed.hasSuffix(":") && !trimmed.contains(": ") {
                let sectionTitle = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces).lowercased()
                let isMatch = (sectionTitle == target) ||
                (target.contains("sidecar") && (sectionTitle.contains("sidecar") || sectionTitle.contains("ipad")))
                
                if isMatch {
                    capturing = true
                    continue
                } else if capturing {
                    break
                }
            }
            
            if capturing {
                let parts = trimmed.split(separator: ":", maxSplits: 1)
                if parts.count == 2 {
                    let key = localizeKey(String(parts[0]).trimmingCharacters(in: .whitespaces))
                    let value = localizeValue(String(parts[1]).trimmingCharacters(in: .whitespaces))
                    details.append(DisplayDetailItem(key: key, value: value))
                }
            }
        }
        
        return details
    }
    
    private static func parseGPUDetails(from fullText: String) -> [DisplayDetailItem] {
        let lines = fullText.components(separatedBy: .newlines)
        var details: [DisplayDetailItem] = []
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed == "Displays:" { break }
            if trimmed == "Graphics/Displays:" { continue }
            
            let parts = trimmed.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                let rawKey = String(parts[0]).trimmingCharacters(in: .whitespaces)
                let rawVal = String(parts[1]).trimmingCharacters(in: .whitespaces)
                details.append(DisplayDetailItem(key: localizeKey(rawKey), value: localizeValue(rawVal)))
            }
        }
        
        return details
    }
    // MARK: - Localization
    
    private static func localizeKey(_ rawKey: String) -> String {
        switch rawKey {
        case "Resolution": return NSLocalizedString("display.key.resolution", comment: "")
        case "UI Looks like": return NSLocalizedString("display.key.ui_looks_like", comment: "")
        case "Main Display": return NSLocalizedString("display.key.main_display", comment: "")
        case "Mirror": return NSLocalizedString("display.key.mirror", comment: "")
        case "Mirror Status": return NSLocalizedString("display.key.mirror_status", comment: "")
        case "Online": return NSLocalizedString("display.key.online", comment: "")
        case "Rotation": return NSLocalizedString("display.key.rotation", comment: "")
        case "Automatically Adjust Brightness": return NSLocalizedString("display.key.auto_brightness", comment: "")
        case "Television": return NSLocalizedString("display.key.television", comment: "")
        case "Connection Type": return NSLocalizedString("display.key.connection_type", comment: "")
        case "Framebuffer Depth": return NSLocalizedString("display.key.framebuffer_depth", comment: "")
        case "Display Serial Number": return NSLocalizedString("display.key.serial_number", comment: "")
        case "Display Type": return NSLocalizedString("display.key.display_type", comment: "")
        case "Adapter Type": return NSLocalizedString("display.key.adapter_type", comment: "")
        case "Adapter Firmware Version": return NSLocalizedString("display.key.adapter_firmware", comment: "")
        case "Ambient Brightness Enabled": return NSLocalizedString("display.key.ambient_brightness", comment: "")
        case "True Tone": return NSLocalizedString("display.key.true_tone", comment: "")
        case "HDR": return NSLocalizedString("display.key.hdr", comment: "")
        case "Refresh Rate": return NSLocalizedString("display.key.refresh_rate", comment: "")
        case "Virtual Device": return NSLocalizedString("display.key.virtual_device", comment: "")
        case "Chipset Model": return NSLocalizedString("gpu.key.chipset_model", comment: "")
        case "Type": return NSLocalizedString("gpu.key.type", comment: "")
        case "Bus": return NSLocalizedString("gpu.key.bus", comment: "")
        case "Slot": return NSLocalizedString("gpu.key.slot", comment: "")
        case "PCIe Lane Width": return NSLocalizedString("gpu.key.pcie_lane_width", comment: "")
        case "Total Number of Cores": return NSLocalizedString("gpu.key.cores", comment: "")
        case "Vendor": return NSLocalizedString("gpu.key.vendor", comment: "")
        case "Metal Support": return NSLocalizedString("gpu.key.metal", comment: "")
        case "VRAM (Total)", "VRAM (Dynamic, Max)": return NSLocalizedString("gpu.key.vram", comment: "")
        case "Device ID": return NSLocalizedString("gpu.key.device_id", comment: "")
        case "Revision ID": return NSLocalizedString("gpu.key.revision_id", comment: "")
        case "ROM Revision": return NSLocalizedString("gpu.key.rom_revision", comment: "")
        case "VBIOS Version": return NSLocalizedString("gpu.key.vbios_version", comment: "")
        case "EFI Driver Version": return NSLocalizedString("gpu.key.efi_driver", comment: "")
        case "Automatic Graphics Switching": return NSLocalizedString("gpu.key.auto_switching", comment: "")
        case "GPU Ejectable": return NSLocalizedString("gpu.key.ejectable", comment: "")
        case "gMux Version": return NSLocalizedString("gpu.key.gmux_version", comment: "")
        default: return rawKey
        }
    }
    
    private static func localizeValue(_ rawValue: String) -> String {
        switch rawValue {
        case "Yes": return NSLocalizedString("display.val.yes", comment: "")
        case "No": return NSLocalizedString("display.val.no", comment: "")
        case "Off": return NSLocalizedString("display.val.off", comment: "")
        case "On": return NSLocalizedString("display.val.on", comment: "")
        case "Supported": return NSLocalizedString("display.val.supported", comment: "")
        case "Built-In": return NSLocalizedString("display.val.built_in", comment: "")
        case "External": return NSLocalizedString("display.val.external", comment: "")
        case "Hardware Mirror": return NSLocalizedString("display.val.hardware_mirror", comment: "")
        case "Software Mirror": return NSLocalizedString("display.val.software_mirror", comment: "")
        default: return rawValue
        }
    }
    
    static func openDisplaySettings() {
        let preferenceURL: URL?
        if #available(macOS 13.0, *) {
            preferenceURL = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")
        } else {
            preferenceURL = URL(string: "x-apple.systempreferences:com.apple.preference.displays")
        }
        if let url = preferenceURL {
            NSWorkspace.shared.open(url)
        }
    }
}

private func displayImage(for name: String, rawName: String, index: Int, hasBuiltIn: Bool) -> NSImage {
    let lowerName = name.lowercased()
    let lowerRawName = rawName.lowercased()
    let fallbackImage = NSImage(systemSymbolName: "display", accessibilityDescription: nil) ?? NSImage()
    if index == 0 && hasBuiltIn {
        let imageName = lowerName.contains("imac") ? "iMac" : "MacBook"
        return NSImage(named: imageName) ?? fallbackImage
    }
    if lowerName.contains("sidecar") || lowerRawName.contains("sidecar") || lowerName.contains("ipad") || lowerRawName.contains("ipad") {
        return NSImage(named: "iPad") ?? NSImage(systemSymbolName: "ipad.landscape", accessibilityDescription: nil) ?? fallbackImage
    }
    if lowerName.contains("tv") || lowerRawName.contains("tv") || lowerName.contains("television") {
        return NSImage(named: "TV") ?? NSImage(systemSymbolName: "tv", accessibilityDescription: nil) ?? fallbackImage
    }
    return NSImage(named: "Display") ?? fallbackImage
}

struct DisplaysView: View {
    @State private var displays: [DisplayInfo] = DisplaysViewModel.buildDisplayList()
    @State private var currentIndex: Int = 0
    @State private var isAnimated = false
    @State private var scrollMonitor: Any?
    @State private var lastSwipeTime: Date = .distantPast
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            if displays.isEmpty {
                emptyStateView
            } else {
                carouselSection
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 30)
                            .onEnded { value in
                                guard displays.count > 1 else { return }
                                if value.translation.width < -40 { nextDisplay() }
                                else if value.translation.width > 40 { previousDisplay() }
                            }
                    )
            }
            Spacer()
            settingsButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            refreshDisplays()
            isAnimated = true
            setupTrackpadSwipe()
        }
        .onDisappear {
            isAnimated = false
            removeTrackpadSwipe()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refreshDisplays()
        }
    }
    
    private func refreshDisplays() {
        HCDisplay.shared.reset()
        displays = DisplaysViewModel.buildDisplayList()
        if currentIndex >= displays.count { currentIndex = max(0, displays.count - 1) }
    }
    
    private var carouselSection: some View {
        VStack(spacing: 16) {
            HStack(spacing: 24) {
                if displays.count > 1 {
                    Button(action: previousDisplay) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(currentIndex > 0 ? .primary : .secondary.opacity(0.3))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentIndex == 0)
                }
                if displays.indices.contains(currentIndex) {
                    DisplayCardView(display: displays[currentIndex], isAnimated: isAnimated)
                        .id(displays[currentIndex].id)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
                if displays.count > 1 {
                    Button(action: nextDisplay) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(currentIndex < displays.count - 1 ? .primary : .secondary.opacity(0.3))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentIndex >= displays.count - 1)
                }
            }
            if displays.count > 1 {
                HStack(spacing: 8) {
                    ForEach(0..<displays.count, id: \.self) { index in
                        Circle()
                            .fill(index == currentIndex ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 6, height: 6)
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) { currentIndex = index }
                            }
                    }
                }
            }
        }
    }
    
    private func previousDisplay() {
        guard currentIndex > 0 else { return }
        withAnimation(.easeInOut(duration: 0.2)) { currentIndex -= 1 }
    }
    private func nextDisplay() {
        guard currentIndex < displays.count - 1 else { return }
        withAnimation(.easeInOut(duration: 0.2)) { currentIndex += 1 }
    }
    private func setupTrackpadSwipe() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard displays.count > 1 else { return event }
            if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) && abs(event.scrollingDeltaX) > 15 {
                let now = Date()
                if now.timeIntervalSince(lastSwipeTime) > 0.35 {
                    lastSwipeTime = now
                    if event.scrollingDeltaX < 0 { nextDisplay() } else { previousDisplay() }
                }
            }
            return event
        }
    }
    private func removeTrackpadSwipe() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text(NSLocalizedString("displays.none", comment: "No displays detected"))
                .font(.headline)
        }
        .frame(maxWidth: .infinity, minHeight: 250)
    }
    private var settingsButton: some View {
        Button(action: { DisplaysViewModel.openDisplaySettings() }) {
            Text(NSLocalizedString("button.displays_settings", comment: "Displays Settings button"))
                .font(.system(size: 13, weight: .regular))
                .frame(minWidth: 130)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .padding(.bottom, 24)
        .opacity(isAnimated ? 1.0 : 0.0)
        .animation(.easeIn(duration: 0.2).delay(0.25), value: isAnimated)
    }
}
private struct DisplayCardView: View {
    let display: DisplayInfo
    let isAnimated: Bool
    @State private var showPopover = false
    @State private var isHovering = false
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: display.image)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 120, height: 120)
                .foregroundColor(.primary)
                .padding(.top, 20)
            Text(display.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            VStack(spacing: 4) {
                Text(display.resolution)
                Text(display.refreshRate)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.primary.opacity(0.55))
            .padding(.bottom, 20)
        }
        .frame(width: 280)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(isHovering ? 0.14 : 0.08)))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(isHovering ? 0.15 : 0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 15, x: 0, y: 4)
        .scaleEffect(isHovering ? 1.01 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onTapGesture { showPopover.toggle() }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            DisplayDetailsPopover(display: display)
        }
    }
}
private struct DisplayDetailsPopover: View {
    let display: DisplayInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(nsImage: display.image)
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
                Text(display.name)
                    .font(.system(size: 13, weight: .bold))
            }
            Divider()
            if display.detailedInfo.isEmpty {
                Text(NSLocalizedString("displays.no_additional_info", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            } else {
                detailsGrid(items: display.detailedInfo)
            }
            if !display.gpuInfo.isEmpty {
                Divider().padding(.top, 2)
                HStack(spacing: 8) {
                    Image(systemName: "cpu")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 20, height: 20)
                    Text(NSLocalizedString("gpu.section_title", comment: ""))
                        .font(.system(size: 13, weight: .bold))
                }
                detailsGrid(items: display.gpuInfo)
            }
        }
        .padding(16)
        .frame(minWidth: 360, maxWidth: 460)
    }
    @ViewBuilder
    private func detailsGrid(items: [DisplayDetailItem]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            ForEach(items) { item in
                GridRow {
                    Text(item.key + ":")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.trailing)
                    Text(item.value)
                        .font(.system(size: 12))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.leading)
                }
            }
        }
    }
}
