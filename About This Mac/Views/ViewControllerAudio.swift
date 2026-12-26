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
    @State private var isSpecsPopoverPresented: Bool = false
    
    @State private var audioInfo: AudioInfo = HCAudio.shared.getAudioInfo()
    @State private var coreAudioRefreshTrigger: UUID = UUID()
    
    // Состояния для всплывающего уведомления при копировании
    @State private var showToast: Bool = false
    @State private var toastMessage: String = ""
    
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Spacer()
                VStack(spacing: 7) {
                    Image(systemName: fetchAudioSystemIcon())
                        .resizable()
                        .renderingMode(.template)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 80, height: 80)
                        .foregroundColor(.primary)
                        .padding(.bottom, 16)
                        .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 8)
                        .id(coreAudioRefreshTrigger)
                    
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
            
            // MARK: - Toast Overlay
            if showToast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(toastMessage)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow).cornerRadius(10))
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showToast)
            }
        }
        .onAppear {
            deviceManager.updateDevices()
            deviceManager.updateActiveDeviceFromSystem()
            deviceManager.refreshExtendedAudioControls()
            refreshSystemAudioInfo()
            setupCoreAudioListener()
        }
        .onChange(of: deviceManager.selectedOutputDeviceID) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                refreshSystemAudioInfo()
            }
        }
        .onChange(of: selectedTab) { deviceManager.refreshSampleRates(isInput: selectedTab == 1); if selectedTab == 1 { deviceManager.activateInputTab() } else { deviceManager.deactivateInputTab() } }
        .onDisappear { deviceManager.deactivateInputTab() }
        .onChange(of: deviceManager.selectedInputDeviceID) {
            deviceManager.refreshExtendedAudioControls(); deviceManager.refreshSampleRates(isInput: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                refreshSystemAudioInfo()
            }
        }
    }
    
    private func refreshSystemAudioInfo() {
        Task.detached(priority: .userInitiated) {
            let info = HCAudio.shared.getAudioInfo()
            await MainActor.run {
                self.audioInfo = info
                self.coreAudioRefreshTrigger = UUID()
            }
        }
    }
    
    private func setupCoreAudioListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                deviceManager.updateDevices()
                deviceManager.updateActiveDeviceFromSystem()
                refreshSystemAudioInfo()
            }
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
            
            VStack(alignment: .leading, spacing: 4) {
                let isMuted = selectedTab == 0 ? deviceManager.outputMuted : deviceManager.inputMuted
                let vol = selectedTab == 0 ? deviceManager.outputVolume : deviceManager.inputVolume
                HStack(spacing: 6) {
                    Text(selectedTab == 0 ? LocalizedStringKey("audio.volume_output") : LocalizedStringKey("audio.volume_input")).font(.system(size: 11)).foregroundColor(.secondary)
                    Spacer()
                    Text(isMuted ? NSLocalizedString("audio.muted", value: "Без звука", comment: "") : "\(Int((vol * 100).rounded()))%").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(isMuted ? .red : .secondary)
                    Button { deviceManager.toggleMute(isInput: selectedTab == 1) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: selectedTab == 0 ? (deviceManager.outputMuted ? "speaker.slash.fill" : "speaker.fill") : (deviceManager.inputMuted ? "mic.slash.fill" : "mic.fill"))
                            Text(isMuted ? NSLocalizedString("audio.unmute", value: "Включить звук", comment: "") : NSLocalizedString("audio.mute", value: "Mute", comment: ""))
                        }.font(.system(size: 10, weight: .semibold)).foregroundColor(isMuted ? .white : .accentColor).padding(.horizontal, 8).padding(.vertical, 2.5)
                        .background(Capsule().fill(isMuted ? Color.red : Color.accentColor.opacity(0.16))).overlay(Capsule().strokeBorder(isMuted ? Color.red : Color.accentColor.opacity(0.45), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 8) {
                    Image(systemName: selectedTab == 0 ? "speaker.fill" : "mic.fill").font(.system(size: 11)).foregroundColor(.secondary)
                    Slider(value: selectedTab == 0 ? $deviceManager.outputVolume : $deviceManager.inputVolume, in: 0...1).accentColor(isMuted ? .gray : .blue)
                    Image(systemName: selectedTab == 0 ? "speaker.wave.3.fill" : "mic.and.signal.meter.fill").font(.system(size: 11)).foregroundColor(.secondary)
                }.labelsHidden()
            }.padding(.top, 2)

            if selectedTab == 0 && deviceManager.hasBalanceControl {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(NSLocalizedString("audio.balance", value: "Баланс", comment: "")).font(.system(size: 11)).foregroundColor(.secondary)
                        Spacer()
                        Button(balanceLabel) { deviceManager.setOutputBalance(0.5) }.buttonStyle(.plain).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text("L").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(.secondary)
                        Slider(value: Binding(get: { deviceManager.outputBalance }, set: { deviceManager.setOutputBalance($0) }), in: 0...1).accentColor(.blue)
                        Text("R").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(.secondary)
                    }.labelsHidden()
                }
            }

            if selectedTab == 1 {
                VStack(alignment: .leading, spacing: 4) {
                    let level = Double(min(max(deviceManager.inputLevel, 0), 1))
                    HStack {
                        Text(NSLocalizedString("audio.input_level", value: "Уровень сигнала", comment: "")).font(.system(size: 11)).foregroundColor(.secondary)
                        Spacer()
                        Text("\(Int((level * 100).rounded()))%").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundColor(.secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.1))
                            Capsule().fill(level > 0.85 ? Color.red : (level > 0.65 ? Color.orange : Color.green)).frame(width: max(0, geo.size.width * level))
                        }
                    }.frame(height: 5)
                    Button { deviceManager.toggleMicLoopback() } label: {
                        Label(deviceManager.isLoopbackActive ? NSLocalizedString("audio.stop_loopback", value: "Остановить прослушивание", comment: "") : NSLocalizedString("audio.listen_mic", value: "Прослушать микрофон", comment: ""), systemImage: deviceManager.isLoopbackActive ? "stop.circle.fill" : "ear.badge.waveform").font(.system(size: 11))
                    }.controlSize(.small).tint(deviceManager.isLoopbackActive ? .red : .accentColor)
                }
            }

            if !deviceManager.availableSampleRates.isEmpty {
                HStack {
                    Text(NSLocalizedString("audio.sample_rate", value: "Частота дискретизации", comment: "")).font(.system(size: 11)).foregroundColor(.secondary)
                    Spacer()
                    Menu {
                        ForEach(deviceManager.availableSampleRates, id: \.self) { rate in
                            Button { deviceManager.setSampleRate(rate, isInput: selectedTab == 1) } label: {
                                HStack { Text(formatSampleRate(rate)); if abs(rate - deviceManager.currentSampleRate) < 1 { Image(systemName: "checkmark") } }
                            }
                        }
                    } label: {
                        Text(formatSampleRate(deviceManager.currentSampleRate))
                            .font(.system(size: 11, weight: .medium, design: .monospaced)).padding(.horizontal, 8).padding(.vertical, 3).background(Color(NSColor.controlBackgroundColor).opacity(0.6)).cornerRadius(6)
                    }.menuStyle(.borderlessButton).fixedSize()
                }
            }
        }
    }
    

    private var balanceLabel: String { let d = deviceManager.outputBalance - 0.5; return abs(d) < 0.02 ? NSLocalizedString("audio.balance_center", value: "Центр", comment: "") : (d < 0 ? "L \(Int((abs(d)*200).rounded()))%" : "R \(Int((abs(d)*200).rounded()))%") }
    private func formatSampleRate(_ r: Double) -> String { guard r > 0 else { return "—" }; let k = r / 1000.0; return k.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(k)) kHz" : String(format: "%.1f kHz", k) }

    private func localizeDeviceName(_ name: String) -> String {
        let name = name.replacingOccurrences(
            of: "\\s*\\(0x[0-9a-fA-F]+\\)",
            with: "",
            options: .regularExpression
        ).trimmingCharacters(in: .whitespaces)
        let lower = name.lowercased()
        
        if lower == "airplay" {
            let sourceName = getActiveCoreAudioSourceName()
            if !sourceName.isEmpty && sourceName.lowercased() != "airplay" {
                return sourceName
            }
            if !audioInfo.codecName.isEmpty && audioInfo.codecName.lowercased() != "airplay" {
                return audioInfo.codecName
            }
        }
        
        if lower.contains("внешние наушники") || lower == "наушники" ||
            lower.contains("external headphones") || lower == "headphones" ||
            lower.contains("écouteurs") || lower.contains("kopfhörer") ||
            lower.contains("cuffie") || lower.contains("auriculares") {
            return NSLocalizedString("audio.device.external_headphones", value: "External Headphones", comment: "")
        }
        if lower.contains("mac mini") && (lower.contains("динамики") || lower.contains("speakers") || lower.contains("haut-parleurs") || lower.contains("lautsprecher") || lower.contains("altoparlanti") || lower.contains("altavoces")) {
            return NSLocalizedString("audio.device.mac_mini_speakers", value: "Mac mini Speakers", comment: "")
        }
        if lower.contains("встроенные динамики") || lower.contains("built-in speakers") ||
            lower.contains("haut-parleurs") || lower.contains("lautsprecher") ||
            lower.contains("altoparlanti") || lower.contains("altavoces") {
            return NSLocalizedString("audio.device.builtin_speakers", value: "Built-in Speakers", comment: "")
        }
        if lower.contains("встроенный микрофон") || lower.contains("built-in microphone") {
            return NSLocalizedString("audio.device.builtin_mic", value: "Built-in Microphone", comment: "")
        }
        
        return name
    }
    
    private var deviceMenuPicker: some View {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        let activeDS = currentSelectedID != 0 ? deviceManager.activeDataSourceID(for: currentSelectedID, isInput: selectedTab == 1) : nil
        let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID && ($0.dataSourceID == nil || $0.dataSourceID == activeDS) }) ?? currentDevices.first(where: { $0.id == currentSelectedID })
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
                    ForEach(currentDevices, id: \.uid) { device in
                        let isSelected = (device.id == currentSelectedID) && (device.dataSourceID == nil || device.dataSourceID == activeDS)
                        let resolvedName = localizeDeviceName(device.name)
                        
                        Button(action: {
                            deviceManager.selectDevice(device)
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
                                
                                Text(resolvedName)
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
            .padding(10)
            .frame(minWidth: 295, idealWidth: 330, maxWidth: 440, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
// MARK: - Specifications Section (Click-to-Copy + Hex Tooltips + Adaptive Width)
extension AudioView {
    private var contentSpecsSection: some View {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID })
        let rawDeviceName = activeDevice?.name ?? String(localized: "audio.no_devices")
        let displayTitle = localizeDeviceName(
            (!audioInfo.codecName.isEmpty && selectedTab == 0) ? audioInfo.codecName : rawDeviceName
        )
        let transportText = (!audioInfo.driver.isEmpty && selectedTab == 0)
            ? audioInfo.driver
            : parseTransportType(for: rawDeviceName)
        let vendorText = (!audioInfo.vendorName.isEmpty && selectedTab == 0)
            ? audioInfo.vendorName
            : parseManufacturer(for: rawDeviceName)
        let subtitle = [transportText, vendorText]
            .filter { !$0.isEmpty && $0 != "—" }
            .joined(separator: " · ")

        return Button {
            isSpecsPopoverPresented.toggle()
        } label: {
            HStack(spacing: 10) {
                // Монохромная иконка устройства
                Image(systemName: fetchAudioSystemIcon())
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                Image(systemName: isSpecsPopoverPresented ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor).opacity(menuOpacity == 0.2 ? 0.1 : max(menuOpacity, 0.38)))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isSpecsPopoverPresented, arrowEdge: .bottom) {
            specsPopoverContent(activeDevice: activeDevice, rawDeviceName: rawDeviceName)
        }
    }

    @ViewBuilder
    private func specsPopoverContent(activeDevice: AudioDevice?, rawDeviceName: String) -> some View {
        let hasHCAudioData = selectedTab == 0 && (
            !audioInfo.vendorName.isEmpty ||
            !audioInfo.codecName.isEmpty ||
            !audioInfo.layoutId.isEmpty ||
            !audioInfo.deviceName.isEmpty
        )
        let driverUpper = audioInfo.driver.uppercased()
        let isBluetooth = driverUpper.contains("BLUETOOTH") || driverUpper.contains("ВLUETOOTH")
        let isBuiltInMac = driverUpper == "BUILT-IN" || driverUpper == "VIRTUAL" || driverUpper == "AIRPLAY"
        let isWirelessOrDigital = driverUpper == "USB" ||
            driverUpper == "HDMI" ||
            driverUpper == "DISPLAYPORT" ||
            isBluetooth ||
            isBuiltInMac

        VStack(spacing: 5) {
            if activeDevice == nil {
                AudioSpecRow(label: String(localized: "audio.class"), value: "—")
                AudioSpecRow(label: String(localized: "audio.device_name"), value: rawDeviceName)
                AudioSpecRow(label: String(localized: "audio.manufacturer"), value: "—")
            } else if hasHCAudioData {
                if !audioInfo.driver.isEmpty {
                    AudioSpecRow(
                        label: isWirelessOrDigital
                            ? NSLocalizedString("audio.spec.transport", value: "Transport", comment: "")
                            : NSLocalizedString("audio.spec.driver", value: "Driver", comment: ""),
                        value: audioInfo.driver
                    )
                }
                if !audioInfo.codecName.isEmpty {
                    AudioSpecRow(
                        label: isWirelessOrDigital
                            ? NSLocalizedString("audio.spec.product", value: "Product", comment: "")
                            : NSLocalizedString("audio.spec.codec", value: "Codec", comment: ""),
                        value: localizeDeviceName(audioInfo.codecName),
                        tooltip: audioInfo.codecHex
                    )
                }
                if !audioInfo.vendorName.isEmpty && !isBluetooth {
                    AudioSpecRow(
                        label: (driverUpper == "HDMI" || driverUpper == "DISPLAYPORT")
                            ? NSLocalizedString("audio.spec.graphics_card", value: "Graphics Card", comment: "")
                            : NSLocalizedString("audio.spec.vendor", value: "Vendor", comment: ""),
                        value: audioInfo.vendorName,
                        tooltip: audioInfo.vendorHex
                    )
                }
                if !audioInfo.deviceName.isEmpty && !isBuiltInMac {
                    AudioSpecRow(
                        label: isBluetooth
                            ? NSLocalizedString("audio.spec.interface", value: "Interface", comment: "")
                            : NSLocalizedString("audio.spec.device_id", value: "Device ID", comment: ""),
                        value: audioInfo.deviceName,
                        tooltip: audioInfo.deviceHex
                    )
                }
                if !audioInfo.layoutId.isEmpty && !isBluetooth {
                    AudioSpecRow(
                        label: NSLocalizedString("audio.spec.layout_id", value: "Layout ID", comment: ""),
                        value: audioInfo.layoutId
                    )
                }
            } else {
                AudioSpecRow(label: String(localized: "audio.class"), value: parseTransportType(for: rawDeviceName))
                AudioSpecRow(label: String(localized: "audio.device_name"), value: localizeDeviceName(rawDeviceName))
                AudioSpecRow(label: String(localized: "audio.manufacturer"), value: parseManufacturer(for: rawDeviceName))
            }
        }
        .padding(10)
        .frame(minWidth: 280, idealWidth: 320, maxWidth: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func AudioSpecRow(label: String, value: String, tooltip: String = "") -> some View {
        AudioSpecRowView(label: label, value: value, tooltip: tooltip) { copiedText in
            copyToClipboard(text: copiedText)
            triggerToast(message: NSLocalizedString("copied", value: "Copied", comment: "Copied success message"))
        }
    }

    private func copyToClipboard(text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(text, forType: .string)
    }
    
    private func triggerToast(message: String) {
        toastMessage = message
        withAnimation {
            showToast = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation {
                showToast = false
            }
        }
    }
}
// MARK: - Interface Icon Management Logic (From Donor)
extension AudioView {
    private func getMenuDeviceIcon(_ name: String) -> String {
        if selectedTab == 1 {
            let lower = name.lowercased()
            if lower.contains("наушники") || lower.contains("headph") || lower.contains("headset") || lower.contains("airpods") {
                return "headphones"
            }
            return "mic.fill"
        }
        
        let lower = name.lowercased()
        if lower == "airplay" {
            let realName = localizeDeviceName(name)
            return resolveIconForDevice(driver: "AIRPLAY", codec: realName, device: name, activeSource: realName)
        }
        
        return resolveIconForDevice(
            driver: "",
            codec: name,
            device: name,
            activeSource: ""
        )
    }
    
    private func fetchAudioSystemIcon() -> String {
        let currentDevices = selectedTab == 0 ? deviceManager.outputDevices : deviceManager.inputDevices
        let currentSelectedID = selectedTab == 0 ? deviceManager.selectedOutputDeviceID : deviceManager.selectedInputDeviceID
        
        guard let activeDevice = currentDevices.first(where: { $0.id == currentSelectedID }) else {
            return selectedTab == 0 ? "speaker.wave.2.fill" : "mic.fill"
        }
        
        if selectedTab == 1 {
            return getMenuDeviceIcon(activeDevice.name)
        }
        
        return resolveIconForDevice(
            driver: audioInfo.driver,
            codec: audioInfo.codecName.isEmpty ? activeDevice.name : audioInfo.codecName,
            device: audioInfo.deviceName.isEmpty ? activeDevice.name : audioInfo.deviceName,
            activeSource: getActiveCoreAudioSourceName()
        )
    }
    
    private func resolveIconForDevice(driver: String, codec: String, device: String, activeSource: String) -> String {
        let driverUp = driver.uppercased()
        let codecUp = codec.uppercased()
        let deviceUp = device.uppercased()
        let sourceUp = activeSource.uppercased()
        let allText = "\(driverUp) \(codecUp) \(deviceUp) \(sourceUp)"
        
        // 0. AirPlay
        if driverUp == "AIRPLAY" || allText.contains("AIRPLAY") {
            return "airplayaudio"
        }
        
        // 1. Headphones / Headsets
        if allText.contains("НАУШНИКИ") || allText.contains("HEADPH") ||
            allText.contains("HEADSET") || allText.contains("EARPHONES") ||
            allText.contains("AIRPODS") || allText.contains("HOCO") ||
            allText.contains("W35") || allText.contains("SAMSUNG") {
            return "headphones"
        }
        
        // 2. Built-in Mac / Hackintosh Speakers
        if allText.contains("MAC MINI") || allText.contains("ДИНАМИКИ") ||
            allText.contains("BUILT-IN") || allText.contains("ВСТРОЕНН") ||
            driverUp.contains("APPLEALC") || driverUp.contains("HDAUNIVERSAL") ||
            codecUp.contains("REALTEK") || codecUp.contains("ALC") {
            
            let modelID = HCMacModel.shared.getModelIdentifier().lowercased()
            if modelID.contains("imac") { return "desktopcomputer" }
            if modelID.contains("macpro") { return "macpro.gen3.fill" }
            if modelID.contains("mini") || modelID.contains("mac16,10") { return "macmini.fill" }
            if modelID.contains("macbook") || modelID.contains("book") { return "laptopcomputer" }
            if modelID.contains("studio") { return "macstudio.fill" }
            
            return "macmini.fill"
        }
        
        // 3. Bluetooth Speakers
        if driverUp.contains("BLUETOOTH") || driverUp.contains("ВLUETOOTH") ||
            allText.contains("BLUETOOTH") || allText.contains("COLUMN") ||
            allText.contains("EDIFIER") || allText.contains("SOUNDBAR") ||
            allText.contains("JBL") || allText.contains("SONY") ||
            allText.contains("BOSE") || allText.contains("CHARGE") ||
            allText.contains("FLIP") || allText.contains("BOOMBOX") {
            return "hifispeaker.fill"
        }
        
        // 4. TVs
        if allText.contains("TV") || allText.contains("WEBOS") ||
            allText.contains("TOSHIBA") || allText.contains("TELEVISION") {
            return "tv"
        }
        
        // 5. Monitors
        if driverUp == "DISPLAYPORT" || allText.contains("VG32") ||
            allText.contains("DISPLAY") || allText.contains("MONITOR") {
            return "display"
        }
        
        if allText.contains("IMAC") {
            return "desktopcomputer"
        }
        
        // 6. External USB Audio
        if driverUp == "USB" || allText.contains("USB") ||
            allText.contains("OMNI") || allText.contains("SURROUND") {
            return "speaker.wave.2.fill"
        }
        
        return "speaker.wave.2.fill"
    }
    
    private func getActiveCoreAudioSourceName() -> String {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return "" }
        
        var dataSourceID: UInt32 = 0
        var sourceSize = UInt32(MemoryLayout<UInt32>.size)
        var sourceAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(deviceID, &sourceAddress, 0, nil, &sourceSize, &dataSourceID) == noErr else { return "" }
        
        var cfName: Unmanaged<CFString>?
        var nameAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSourceNameForIDCFString,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &dataSourceID) { inputPtr in
            withUnsafeMutablePointer(to: &cfName) { outputPtr in
                var translation = AudioValueTranslation(
                    mInputData: inputPtr,
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: outputPtr,
                    mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
                )
                var translationSize = UInt32(MemoryLayout<AudioValueTranslation>.size)
                return AudioObjectGetPropertyData(deviceID, &nameAddress, 0, nil, &translationSize, &translation)
            }
        }
        if status == noErr, let name = cfName?.takeRetainedValue() as String? {
            return name
        }
        return ""
    }
}
// MARK: - Fallback Parsing Device Name Strings
extension AudioView {
    private func parseTransportType(for name: String) -> String {
        let lowercased = name.lowercased()
        
        if lowercased.contains("iriun") || lowercased.contains("virtual") || lowercased.contains("виртуальное") {
            return NSLocalizedString("virtual_device", comment: "Virtual device transport type")
        }
        if lowercased.contains("внешние наушники") || lowercased.contains("внешний микрофон") ||
            lowercased.contains("external headphones") || lowercased.contains("external microphone") {
            return "Jack"
        }
        if lowercased.contains("realtek") || lowercased.contains("alc") || lowercased.contains("nmxaudio") ||
            lowercased.contains("built-in") || lowercased.contains("динамики") || lowercased.contains("встроенный") ||
            lowercased.contains("микрофон") || lowercased.contains("speakers") || lowercased.contains("microphone") {
            return "Built-in"
        }
        if lowercased.contains("vg32") || lowercased.contains("display") || lowercased.contains("monitor") {
            return "DisplayPort"
        }
        if lowercased.contains("nvidia") || lowercased.contains("hdmi/dp") ||
            lowercased.contains("tv") || lowercased.contains("lg") || lowercased.contains("toshiba") || lowercased.contains("hdmi") ||
            lowercased.contains("line out") || lowercased.contains("линейный выход") ||
            lowercased.contains("digital out") || lowercased.contains("цифровой выход") {
            return "HDMI"
        }
        if lowercased.contains("bluetooth") || lowercased.contains("hoco") || lowercased.contains("w35") ||
            lowercased.contains("airpods") || lowercased.contains("edifier") || lowercased.contains("r1280db") {
            return "Bluetooth"
        }
        
        return "USB"
    }
    
    private func parseManufacturer(for name: String) -> String {
        let lowercased = name.lowercased()
        
        if lowercased.contains("logitech") { return "Logitech" }
        if lowercased.contains("iriun") { return "Iriun" }
        if lowercased.contains("внешние наушники") || lowercased.contains("внешний микрофон") ||
            lowercased.contains("external headphones") || lowercased.contains("external microphone") ||
            lowercased.contains("sennheiser") {
            return "Sennheiser"
        }
        if lowercased.contains("vg32vqm5b") { return "ASUS" }
        if lowercased.contains("lg tv") || lowercased.contains("sscr2") { return "LG" }
        if lowercased.contains("toshiba") { return "TOSHIBA" }
        if lowercased.contains("sb omni") || lowercased.contains("surround") || lowercased.contains("omni") || lowercased.contains("creative") {
            return "Creative Technology Ltd"
        }
        if lowercased.contains("usb audio system") { return "KTMicro" }
        if lowercased.contains("samsung") { return "Samsung" }
        if lowercased.contains("apple") || lowercased.contains("airpods") || lowercased.contains("mac mini") ||
            lowercased.contains("динамики") || lowercased.contains("микрофон") || lowercased.contains("speakers") ||
            lowercased.contains("microphone") || lowercased.contains("iphone") {
            return "Apple Inc"
        }
        if lowercased.contains("hoco") { return "HOCO" }
        if lowercased.contains("edifier") { return "EDIFIER" }
        if lowercased.contains("sony") { return "SONY" }
        if lowercased.contains("jbl") { return "JBL" }
        if lowercased.contains("bose") { return "BOSE" }
        if lowercased.contains("logitech") || lowercased.contains("c920") { return "Logitech" }
        
        if lowercased.contains("realtek") || lowercased.contains("alc") || lowercased.contains("nvidia") || lowercased.contains("nmxaudio") {
            return "NMXAudio"
        }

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
                          ? Color.primary.opacity(0.12)
                          : Color(NSColor.separatorColor).opacity(0))
                    .cornerRadius(10)
            )
            .onHover { h in withAnimation(.linear(duration: 0.25)) { isHovered = h } }
    }
}


private struct AudioSpecRowView: View {
    let label: String
    let value: String
    let tooltip: String
    let onCopy: (String) -> Void

    @State private var isHovered = false

    var body: some View {
        let clickToCopyText = NSLocalizedString("click_to_copy", value: "Click to copy", comment: "Click to copy hint")
        let baseInfo = tooltip.isEmpty ? value : "\(value) [\(tooltip)]"
        let finalTooltip = "\(baseInfo) — \(clickToCopyText)"
        let canCopy = value != "—"

        HStack(spacing: 8) {
            Text(label)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(LocalizedStringKey(value))
                .fontWeight(.medium)
                .foregroundColor(.primary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered && canCopy ? Color.primary.opacity(0.12) : Color.clear)
        )
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .contentShape(Rectangle())
        .onTapGesture {
            guard canCopy else { return }
            onCopy(value)
        }
        .onHover { hovering in
            isHovered = hovering
            if hovering && canCopy {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .help(finalTooltip)
    }
}
