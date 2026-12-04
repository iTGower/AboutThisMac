//
//  ViewControllerAudio.swift
//  About This Mac
//  Created by iTGemini on 14.09.2026.
//

import SwiftUI
import Cocoa
import CoreAudio

// MARK: - Audio View Base
struct AudioView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var deviceManager = AudioDeviceManager()
    @AppStorage("menuBackgroundOpacity") private var menuOpacity: Double = 0
    @State private var selectedTab: Int = 0
    @State private var customModelText: String = ""
    @State private var isDeviceMenuPresented: Bool = false
    
    private var viewModel: AudioInfo {
        HCAudio.shared.getAudioInfo()
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 12) {
                Image(systemName: fetchAudioSystemIcon())
                    .resizable()
                    .renderingMode(.template)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
                    .foregroundColor(.primary)
                    .padding(.bottom, 16)
                    .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 8)
                
                deviceSelectorSection
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(NSColor.windowBackgroundColor).opacity(menuOpacity == 0.2 ? 0.1 : menuOpacity))
                    .cornerRadius(15)
                
                contentSpecsSection
            }
            .frame(width: 295)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            deviceManager.updateDevices()
            deviceManager.updateActiveDeviceFromSystem()
        }
    }
}

// MARK: - UI Components Logic
extension AudioView {
    private var deviceSelectorSection: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer()
                Picker("", selection: $selectedTab) {
                    Text("audio.output").tag(0)
                    Text("audio.input").tag(1)
                }
                .pickerStyle(SegmentedPickerStyle())
                .labelsHidden()
                Spacer()
            }
            
            HStack {
                Spacer()
                deviceMenuPicker
                Spacer()
            }
            
            VStack(alignment: .center, spacing: 4) {
                Text(selectedTab == 0 ? LocalizedStringKey("audio.volume_output") : LocalizedStringKey("audio.volume_input"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                
                HStack(spacing: 8) {
                    Image(systemName: selectedTab == 0 ? "speaker.fill" : "mic.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    
                    Slider(value: selectedTab == 0 ? $deviceManager.outputVolume : $deviceManager.inputVolume, in: 0...1)
                        .accentColor(.blue)
                    
                    Image(systemName: selectedTab == 0 ? "speaker.wave.3.fill" : "mic.and.signal.meter.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .labelsHidden()
            }
            .padding(.top, 4)
        }
    }
    private func localizeDeviceName(_ name: String) -> String {
        let lowercased = name.lowercased()
        
        if lowercased.contains("внешние наушники") || lowercased.contains("external headphones") {
            return "External Headphones"
        }
        if lowercased.contains("динамики mac mini") || lowercased.contains("mac mini speakers") {
            return "Mac mini Speakers"
        }
        if lowercased.contains("встроенный микрофон") || lowercased.contains("built-in microphone") {
            return "Built-in Microphone"
        }
        
        return name // If there are no matches, we return the original name.
    }
    
    private var deviceMenuPicker: some View {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID })
        let activeDeviceName = activeDevice?.name ?? String(localized: "audio.no_devices")
        
        return Button(action: { isDeviceMenuPresented.toggle() }) {
            HStack(spacing: 4) {
                Text(localizeDeviceName(activeDeviceName)).lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.secondary)
            }
            .font(.system(size: 12, weight: .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
            .foregroundColor(.primary)
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(NSColor.separatorColor).opacity(0.5), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isDeviceMenuPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if currentDevices.isEmpty {
                    Text("audio.no_devices")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                } else {
                    ForEach(currentDevices) { device in
                        let isSelected = device.id == currentSelectedID
                        
                        Button(action: {
                            if selectedTab == 0 {
                                deviceManager.selectedOutputDeviceID = device.id
                            } else {
                                deviceManager.selectedInputDeviceID = device.id
                            }
                            isDeviceMenuPresented = false
                        }) {
                            HStack(spacing: 10) {
                                let iconName = getMenuDeviceIcon(device.name)
                                
                                Image(systemName: iconName)
                                    .font(.system(size: 11))
                                    .foregroundColor(isSelected ? .white : .primary)
                                    .padding(5)
                                    .frame(width: 25, height: 25)
                                    .background(isSelected ? Color.blue : Color.primary.opacity(0.2))
                                    .clipShape(Circle())
                                
                                Text(localizeDeviceName(device.name))
                                    .font(.system(size: 13))
                                    .lineLimit(2)
                                    .foregroundColor(.secondary)
                                
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .modifier(MenuHoverModifier())
                    }
                }
            }
            .padding(8)
            .frame(width: 295)
        }
    }
    
    // Dynamic specifications section below the main block
    private var contentSpecsSection: some View {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID })
        let rawDeviceName = activeDevice?.name ?? String(localized: "audio.no_devices")
        let transportType = activeDevice != nil ? parseTransportType(for: rawDeviceName) : "—"
        let manufacturer = activeDevice != nil ? parseManufacturer(for: rawDeviceName) : "—"
        
        return VStack(spacing: 6) {
            AudioSpecRow(label: LocalizedStringKey("audio.class"), value: transportType)
            
            AudioSpecRow(label: LocalizedStringKey("audio.device_name"), value: localizeDeviceName(rawDeviceName))
            
            AudioSpecRow(label: LocalizedStringKey("audio.manufacturer"), value: manufacturer)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
        .background(Color(NSColor.windowBackgroundColor).opacity(menuOpacity == 0 ? 0 : menuOpacity))
        .cornerRadius(15)
    }
    
    // MARK: - Audio Spec Row
    @ViewBuilder
    private func AudioSpecRow(label: LocalizedStringKey, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(LocalizedStringKey(value))
                .fontWeight(.medium)
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.4))
        .cornerRadius(8)
    }
    
    // MARK: - Interface icon management logic
    private func getMenuDeviceIcon(_ name: String) -> String {
        if selectedTab == 1 {
            return "mic.fill"
        }
        
        let lowercased = name.lowercased()
        
        // HEADPHONE PRIORITY
        if lowercased.contains("наушники") || lowercased.contains("headphones") ||
            lowercased.contains("headset") || lowercased.contains("hoco") ||
            lowercased.contains("w35") || lowercased.contains("samsung") {
            return "headphones"
        }
        
        // PRIORITY FOR BLUETOOTH SPEAKERS
        let isBluetooth = parseTransportType(for: name).lowercased().contains("bluetooth")
        if isBluetooth {
            return "hifispeaker.fill"
        }
        
        if lowercased.contains("mac mini") || lowercased.contains("built-in") ||
            lowercased.contains("динамики") || lowercased.contains("встроенный") {
            return "macmini.fill"
        }
        
        if lowercased.contains("tv") || lowercased.contains("lg") || lowercased.contains("webos") { return "tv" }
        if lowercased.contains("tv") || lowercased.contains("Toshiba") { return "tv" }
        if lowercased.contains("vg32") || lowercased.contains("display") || lowercased.contains("monitor") { return "display" }
        
        if lowercased.contains("omni") || lowercased.contains("surround") || lowercased.contains("usb audio") || lowercased.contains("usb") {
            return "speaker.wave.2.fill"
        }
        
        return "speaker.wave.2.fill"
    }
    
    private func fetchAudioSystemIcon() -> String {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        
        guard let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID }) else {
            return selectedTab == 0 ? "speaker.wave.2.fill" : "mic.fill"
        }
        
        let lowercasedName = activeDevice.name.lowercased()
        
        // We check whether these are headphones (even if they are connected via Bluetooth).
        let isHeadphones = lowercasedName.contains("наушники") || lowercasedName.contains("headphones") ||
        lowercasedName.contains("headset") || lowercasedName.contains("hoco") ||
        lowercasedName.contains("w35") || lowercasedName.contains("samsung")
        
        if selectedTab == 0 && isHeadphones {
            return "headphones"
        }
        
        // If it’s Bluetooth but *not* headphones, then it’s a wireless speaker.
        let isBluetooth = parseTransportType(for: activeDevice.name).lowercased().contains("bluetooth")
        if selectedTab == 0 && isBluetooth {
            return "hifispeaker.fill"
        }
        
        // For all other standard wired/integrated devices
        let icon = getMenuDeviceIcon(activeDevice.name)
        if selectedTab == 1 && icon == "headphones" {
            return "headphones"
        }
        
        return selectedTab == 1 ? "mic.fill" : icon
    }
}

// MARK: - Parsing Device Name Strings (Safe approach supporting Localizable.strings keys)
extension AudioView {
    
    private func parseTransportType(for name: String) -> String {
        let lowercased = name.lowercased()
        
        if lowercased.contains("iriun") || lowercased.contains("virtual") || lowercased.contains("виртуальное") {
            return NSLocalizedString("virtual_device", comment: "Virtual device transport type")
        }
        
        if lowercased.contains("внешние наушники") || lowercased.contains("внешний микрофон") {
            return "Jack"
        }
        if lowercased.contains("built-in") || lowercased.contains("динамики") || lowercased.contains("встроенный") || lowercased.contains("микрофон") {
            return "Built-in"
        }
        if lowercased.contains("external headphones") || lowercased.contains("external microphone") {
            return "Jack"
        }
        if lowercased.contains("built-in") || lowercased.contains("speakers") || lowercased.contains("built-in") || lowercased.contains("microphone") {
            return "Built-in"
        }
        if lowercased.contains("vg32") || lowercased.contains("display") || lowercased.contains("monitor") {
            return "DisplayPort"
        }
        if lowercased.contains("tv") || lowercased.contains("lg") || lowercased.contains("hdmi") {
            return "HDMI"
        }
        if lowercased.contains("tv") || lowercased.contains("Toshiba") || lowercased.contains("hdmi") {
            return "HDMI"
        }
        if lowercased.contains("bluetooth") || lowercased.contains("hoco") || lowercased.contains("w35") || lowercased.contains("airpods") {
            return "Bluetooth"
        }
        if lowercased.contains("bluetooth") || lowercased.contains("edifier") || lowercased.contains("r1280db") || lowercased.contains("airpods") {
            return "Bluetooth"
        }
        
        return "USB"
    }
    
    private func parseManufacturer(for name: String) -> String {
        let lowercased = name.lowercased()
        
        if lowercased.contains("iriun") {
            return "Iriun"
        }
        
        if lowercased.contains("внешние наушники") || lowercased.contains("внешний микрофон") || lowercased.contains("sennheiser") {
            return "Sennheiser"
        }
        if lowercased.contains("external headphones") || lowercased.contains("external microphone") || lowercased.contains("sennheiser") {
            return "Sennheiser"
        }
        if lowercased.contains("vg32vqm5b") { return "ASUS" }
        if lowercased.contains("lg tv") || lowercased.contains("sscr2") { return "LG" }
        if lowercased.contains("toshiba tv") || lowercased.contains("toshiba") { return "TOSHIBA" }
        if lowercased.contains("sb omni") || lowercased.contains("surround") || lowercased.contains("omni") || lowercased.contains("creative") {
            return "Creative Technology Ltd"
        }
        if lowercased.contains("usb audio system") { return "KTMicro" }
        if lowercased.contains("samsung") { return "Samsung" }
        
        if lowercased.contains("apple") || lowercased.contains("airpods") || lowercased.contains("mac mini") || lowercased.contains("динамики") || lowercased.contains("микрофон") {
            return "Apple Inc"
        }
        
        if lowercased.contains("apple") || lowercased.contains("airpods") || lowercased.contains("mac mini") || lowercased.contains("speakers") || lowercased.contains("microphone") || lowercased.contains("iphone") {
            return "Apple Inc"
        }
        if lowercased.contains("hoco") { return "HOCO" }
        if lowercased.contains("edifier") { return "EDIFIER" }
        if lowercased.contains("sony") { return "SONY" }
        if lowercased.contains("jbl") { return "JBL" }
        if lowercased.contains("bose") { return "BOSE" }
        if lowercased.contains("iphone") { return "Apple Inc" }
        if lowercased.contains("logitech") || lowercased.contains("c920") { return "Logitech" }
        
        return NSLocalizedString("unknown", comment: "Unknown manufacturer")
    }
}


// MARK: - Helpers Outside Structure
struct MenuHoverModifier: ViewModifier {
    @State private var isHovered = false
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isHovered
                          ? Color.accentColor.opacity(0.5)
                          : Color(NSColor.separatorColor).opacity(0))
                    .cornerRadius(10)
            )
        
            .onHover { h in withAnimation(.linear(duration: 0.25)) { isHovered = h } }
    }
}



