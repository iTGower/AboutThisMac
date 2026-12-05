//
//  ViewControllerDisplays.swift
//  About This Mac
//

import Foundation
import AppKit
import IOKit
import ApplicationServices

struct DisplayInfo: Identifiable {
    let id = UUID()
    let name: String
    let resolution: String
    let refreshRate: String
    let connectionType: AppDisplayConnectionType
    let image: NSImage
}

// MARK: - View Model
enum DisplaysViewModel {
    
    /// Builds the Displays tab cards. Names come from system_profiler (HardwareCollector);
    /// resolution, refresh rate and connection come from CoreGraphics/IOKit. The two lists are
    /// matched by position, assuming both enumerate the displays in the same order.
    static func buildDisplayList() -> [DisplayInfo] {
        let collector = HardwareCollector.shared
        let count = collector.numberOfDisplays
        let activeIDs = fetchActiveDisplayIDs()
        var result: [DisplayInfo] = []
        var hasBuiltInDisplay = false
        
        if activeIDs.count > 0 {
            for id in activeIDs {
                if CGDisplayIsBuiltin(id) == 1 {
                    hasBuiltInDisplay = true
                    break
                }
            }
        }
        
        if count > 0 {
            for i in 0 ..< count {
                let rawName = collector.displayNames.indices.contains(i) ? collector.displayNames[i] : "Display \(i + 1)"
                let rawRes = collector.displayRes.indices.contains(i) ? collector.displayRes[i] : ""
                let rawRefreshRate = collector.displayRefreshRates.indices.contains(i) ? collector.displayRefreshRates[i] : ""
                
                var trimName = trimDisplayName(rawName)
                let trimRes = removeParentheses(rawRes)
                
                var formattedRefreshRate = rawRefreshRate.replacingOccurrences(of: "\\.0+\\s", with: " ", options: .regularExpression)
                var currentRes = trimRes
                
                var rawConnection = "Unknown"
                var systemWidth = 0
                var systemHeight = 0
                var systemRefresh = 0.0
                
                if activeIDs.indices.contains(i) {
                                    let displayID = activeIDs[i]
                                    rawConnection = fetchConnectionType(for: displayID)
                                    
                                    if let mode = CGDisplayCopyDisplayMode(displayID) {
                                        systemRefresh = mode.refreshRate

                                        let matchedScreen = NSScreen.screens.first(where: {
                                            let screenNumber = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                                            return screenNumber == displayID
                                        })

                                        // Show the "looks like" resolution (points), as System Settings does,
                                        // not the physical pixels of a Retina/HiDPI mode.
                                        if let screen = matchedScreen {
                                            let scale = screen.backingScaleFactor
                                            systemWidth = Int(Double(mode.pixelWidth) / scale)
                                            systemHeight = Int(Double(mode.pixelHeight) / scale)
                                        } else {
                                            systemWidth = mode.width
                                            systemHeight = mode.height
                                        }
                                    }
                                }
                
                let lowerName = trimName.lowercased()
                let lowerRawName = rawName.lowercased()
                
                if systemWidth > 0 && systemHeight > 0 {
                    currentRes = "\(systemWidth) x \(systemHeight)"
                }

                if systemRefresh > 0 {
                    formattedRefreshRate = String(format: "%.0f Hz", systemRefresh)
                }

                // Automatic connector detection (if IOKit returned Unknown).
                // Best-effort guess from the display name and refresh rate (high refresh rates
                // usually mean DisplayPort); it is not read from the hardware.
                if rawConnection == "Unknown" {
                    if lowerName.contains("airplay") || lowerName.contains("apple tv") || lowerName.contains("appletv") {
                        rawConnection = "airPlay"
                    } else if lowerName.contains("built") || lowerName.contains("internal") || lowerName.contains("lcd") {
                        rawConnection = "builtIn"
                    } else if lowerName.contains("tv") || lowerName.contains("television") || lowerName.contains("smart") || lowerName.contains("lg") {
                        rawConnection = "hdmi"
                    } else if lowerName.contains("asus") || lowerName.contains("vg32") {
                        if systemRefresh >= 144.0 || formattedRefreshRate.contains("240") || formattedRefreshRate.contains("144") {
                            rawConnection = "displayPort"
                        } else {
                            rawConnection = "hdmi"
                        }
                    } else if systemRefresh >= 144.0 || formattedRefreshRate.contains("240") || formattedRefreshRate.contains("144") {
                        rawConnection = "displayPort"
                    } else if systemRefresh > 0.0 || formattedRefreshRate.contains("100") || formattedRefreshRate.contains("60") {
                        rawConnection = "hdmi"
                    }
                }
                
                // Assigning virtual display names
                if lowerName.contains("sidecar") || lowerName.contains("ipad") || lowerRawName.contains("sidecar") || lowerRawName.contains("ipad") {
                    trimName = "Sidecar Display"
                    if rawConnection == "Unknown" { rawConnection = "airplay" }
                }
                
                let connectionType = AppDisplayConnectionType(rawString: rawConnection)
                let finalImage = displayImage(for: trimName, rawName: rawName, connectionType: connectionType, index: i, hasBuiltIn: hasBuiltInDisplay)
                
                let info = DisplayInfo(
                    name: trimName,
                    resolution: currentRes,
                    refreshRate: formattedRefreshRate,
                    connectionType: connectionType,
                    image: finalImage
                )
                result.append(info)
            }
        }
        
        // Sidecar (iPad as a display) is often missing from system_profiler: add it from
        // NSScreen if it is connected and was not listed above.
        let nsScreens = NSScreen.screens
        for (index, screen) in nsScreens.enumerated() {
            let screenName = screen.localizedName
            let lowerNSName = screenName.lowercased()
            
            if lowerNSName.contains("ipad") || lowerNSName.contains("sidecar") {
                let alreadyExists = result.contains {
                    let nameLower = $0.name.lowercased()
                    return nameLower.contains("ipad") || nameLower.contains("sidecar") || nameLower.contains("itgemini")
                }
                
                if !alreadyExists {
                    let cleanedSidecarName = "Sidecar Display"
                    let rawSize = screen.frame.size
                    let resStr = rawSize.width > 0 ? "\(Int(rawSize.width)) x \(Int(rawSize.height))" : "1116 x 834"
                    
                    let sidecarImage = displayImage(for: cleanedSidecarName, rawName: screenName, connectionType: .sidecar, index: index, hasBuiltIn: hasBuiltInDisplay)
                    
                    let ipadInfo = DisplayInfo(
                        name: cleanedSidecarName,
                        resolution: resStr,
                        refreshRate: "60 Hz",
                        connectionType: .sidecar,
                        image: sidecarImage
                    )
                    result.append(ipadInfo)
                }
            }
        }
        
        return result
    }
    
    // MARK: - System methods for obtaining display IDs
    private static func fetchActiveDisplayIDs() -> [CGDirectDisplayID] {
        let maxDisplays: UInt32 = 16
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
        var displayCount: UInt32 = 0
        
        let result = CGGetActiveDisplayList(maxDisplays, &activeDisplays, &displayCount)
        if result == .success {
            return Array(activeDisplays[0..<Int(displayCount)])
        }
        return []
    }
    
    // MARK: - Low-level analysis of the connection type (IOKit)
    /// Finds the IOFramebuffer whose vendor/product/serial match the display and reads its
    /// transport type. Returns "builtIn", "hdmi", "displayPort", "airPlay" or "Unknown".
    private static func fetchConnectionType(for displayID: CGDirectDisplayID) -> String {
        if CGDisplayIsBuiltin(displayID) == 1 {
            return "builtIn"
        }
        
        let vendorID = CGDisplayVendorNumber(displayID)
        let modelID = CGDisplayModelNumber(displayID)
        let serialNum = CGDisplaySerialNumber(displayID)
        
        let matching = IOServiceMatching("IOFramebuffer")
        var iterator: io_iterator_t = 0
        
        let mainPort: mach_port_t
        if #available(macOS 12.0, *) {
            mainPort = kIOMainPortDefault
        } else {
            mainPort = kIOMasterPortDefault
        }
        
        guard IOServiceGetMatchingServices(mainPort, matching, &iterator) == KERN_SUCCESS else {
            return "Unknown"
        }
        
        var connectionType = "Unknown"
        var service = IOIteratorNext(iterator)
        
        while service != 0 {
            var info: Unmanaged<CFMutableDictionary>?
            
            if IORegistryEntryCreateCFProperties(service, &info, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = info?.takeRetainedValue() as? [String: Any] {
                
                if let displayAttributes = dict["IODisplayAttributes"] as? [String: Any] {
                    let serviceVendor = displayAttributes["DisplayVendorID"] as? UInt32 ?? 0
                    let serviceModel = displayAttributes["DisplayProductID"] as? UInt32 ?? 0
                    let serviceSerial = displayAttributes["DisplaySerialNumber"] as? UInt32 ?? 0
                    
                    if serviceVendor == vendorID && serviceModel == modelID && serviceSerial == serialNum {
                        if let transportType = dict["IOTransportType"] as? String {
                            let lowerTransport = transportType.lowercased()
                            if lowerTransport.contains("hdmi") {
                                connectionType = "hdmi"
                            } else if lowerTransport.contains("displayport") {
                                connectionType = "displayPort"
                            } else if lowerTransport.contains("airplay") {
                                connectionType = "airPlay"
                            }
                        }
                        IOObjectRelease(service)
                        break
                    }
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        IOObjectRelease(iterator)
        return connectionType
    }
}
// MARK: - Action for the Display Settings open button
extension DisplaysViewModel {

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
    
    // Auxiliary placeholder methods: currently they return their input unchanged.
private func trimDisplayName(_ name: String) -> String { return name }
private func removeParentheses(_ res: String) -> String { return res }
private func parseConnectorType(_ type: UInt32) -> String { return "Unknown" }


// MARK: - Connection Type Enum

enum AppDisplayConnectionType: String {
    case builtIn
    case hdmi
    case displayPort
    case thunderbolt
    case usbC
    case airPlay
    case sidecar
    case virtual
    case unknown
    
    var localizedName: String {
        switch self {
        case .builtIn: return NSLocalizedString("displays.internal", comment: "Internal display")
        case .hdmi: return "HDMI"
        case .displayPort: return "DisplayPort"
        case .thunderbolt: return "Thunderbolt"
        case .usbC: return "USB-C"
        case .airPlay: return "AirPlay"
        case .sidecar: return "AirPlay"
        case .virtual: return NSLocalizedString("displays.virtual", comment: "Virtual display")
        case .unknown: return NSLocalizedString("displays.unknown", comment: "Unknown connection")
        }
    }
    
    init(rawString: String) {
        let lower = rawString.lowercased()
        
        if lower.isEmpty {
            self = .unknown
            return
        }
        
        if lower.contains("built") || lower.contains("internal") || lower.contains("lcd") || lower.contains("apple-display") || lower.contains("wswm") {
            self = .builtIn
            return
        }
        
        if lower.contains("thunderbolt") || lower.contains("tbt") {
            self = .thunderbolt
            return
        }
        
        if lower.contains("usb") || lower.contains("type-c") || lower.contains("typec") {
            self = .usbC
            return
        }
        
        if lower.contains("hdmi") {
            self = .hdmi
            return
        }
        
        if lower.contains("displayport") || lower.contains("dp") {
            self = .displayPort
            return
        }
        
        if lower.contains("airplay") {
            self = .airPlay
            return
        }
        
        if lower.contains("sidecar") || lower.contains("ipad") {
            self = .sidecar
            return
        }
        
        if lower.contains("virtual") || lower.contains("splashtop") || lower.contains("duet") || lower.contains("displaylink") || lower.contains("null") || lower.contains("mirror") {
            self = .virtual
            return
        }
        
        self = .unknown
    }
}

// MARK: - Helpers

private func displayImage(for name: String, rawName: String, connectionType: AppDisplayConnectionType, index: Int, hasBuiltIn: Bool) -> NSImage {
    let lowerName = name.lowercased()
    let lowerRawName = rawName.lowercased()
    let fallbackImage = NSImage(systemSymbolName: "display", accessibilityDescription: nil) ?? NSImage()
    if index == 0 && hasBuiltIn {
        let imageName = lowerName.contains("imac")
        ? genericImacImageNameForCurrentOS()
        : genericMacBookImageNameForCurrentOS()
        
        return NSImage(named: imageName) ?? fallbackImage
    }
    
    if connectionType == .sidecar || lowerName.contains("sidecar") || lowerRawName.contains("sidecar") || lowerName.contains("ipad") || lowerRawName.contains("ipad") {
        return NSImage(named: "iPad") ?? NSImage(systemSymbolName: "ipad.landscape", accessibilityDescription: nil) ?? fallbackImage
    }
    
    if lowerName.contains("tv") || lowerRawName.contains("tv") || lowerName.contains("television") {
        return NSImage(named: "TV") ?? NSImage(systemSymbolName: "tv", accessibilityDescription: nil) ?? fallbackImage
    }
    
    return NSImage(named: genericLCDImageNameForCurrentOS()) ?? fallbackImage
}

private func genericImacImageNameForCurrentOS() -> String { return "iMac" }
private func genericMacBookImageNameForCurrentOS() -> String { return "MacBook" }
private func genericLCDImageNameForCurrentOS() -> String { return "Display" }

// MARK: - Displays View
import SwiftUI

struct DisplaysView: View {
    let displays = DisplaysViewModel.buildDisplayList()
    
    @State private var isAnimated = false
    
    private let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 240), spacing: 20)
    ]
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                if displays.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "display.trianglebadge.exclamationmark")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text(NSLocalizedString("displays.none", value: "No displays detected", comment: "No displays found"))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                            VStack(spacing: 12) {
                                Image(nsImage: display.image)
                                    .renderingMode(.template)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 110, height: 110)
                                    .foregroundColor(.primary)
                                    .padding(.top, 16)
                                Text(display.name)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                    .multilineTextAlignment(.center)
                               /* Text(display.connectionType.localizedName)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.primary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())*/
                                
                                VStack(spacing: 4) {
                                    Text(display.resolution)
                                    Text(display.refreshRate)
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.primary)
                                .padding(.bottom, 16)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
                            .background(RoundedRectangle(cornerRadius: 15).fill(Color.black.opacity(0.08)))
                            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.05), lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.1), radius: 15, x: 0, y: 2)
                            .opacity(isAnimated ? 1 : 0)
                            .scaleEffect(isAnimated ? 1 : 0.95)
                            .animation(
                                .easeOut(duration: 0.2).delay(Double(index) * 0.02),
                                value: isAnimated
                            )
                        }
                    }
                    .padding(20)
                }
            }
            
            Button(action: { openSystemDisplaysSettings() }) {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            isAnimated = true
        }
        .onDisappear {
            isAnimated = false
        }
    }
    
    private func openSystemDisplaysSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

