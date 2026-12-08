//
//  ViewControllerStorage.swift
//  About This Mac
//
//  Created by iTGemini on 08.11.2026.
//

import AppKit
import SwiftUI

// MARK: - CLEAN AND STABLE SWIFTUI VIEW

struct StorageView: View {
    
    @StateObject private var driveManager = HCDriveManager.shared
    @State private var isAnimated = false
    @State private var currentDriveIndex: Int = 0
    
    // For tracking two-finger swipes on the trackpad
    @State private var scrollMonitor: Any?
    @State private var lastSwipeTime: Date = .distantPast
    
    var body: some View {
        VStack(spacing: 0) {
            if driveManager.drives.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                
                HStack(spacing: 16) {
                    // Left shift arrow
                    Button(action: previousDrive) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(currentDriveIndex == 0 ? Color.secondary.opacity(0.2) : Color.primary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDriveIndex == 0)
                    
                    // Display area for the current storage card
                    ZStack {
                        ForEach(Array(driveManager.drives.enumerated()), id: \.element.id) { index, drive in
                            if index == currentDriveIndex {
                                StorageDriveCardView(drive: drive, isAnimated: isAnimated)
                                    .transition(.asymmetric(
                                        insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .leading).combined(with: .opacity)
                                    ))
                            }
                        }
                    }
                    .frame(width: 295)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 20, coordinateSpace: .local)
                            .onEnded { value in
                                guard driveManager.drives.count > 1 else { return }
                                if value.translation.width < -30 {
                                    nextDrive()
                                } else if value.translation.width > 30 {
                                    previousDrive()
                                }
                            }
                    )
                    // Right shift arrow
                    Button(action: nextDrive) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(currentDriveIndex == driveManager.drives.count - 1 ? Color.secondary.opacity(0.2) : Color.primary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDriveIndex == driveManager.drives.count - 1)
                }
                .padding(.horizontal, 8)
                
                if driveManager.drives.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(0..<driveManager.drives.count, id: \.self) { index in
                            Circle()
                                .fill(index == currentDriveIndex ? Color.primary.opacity(0.7) : Color.primary.opacity(0.2))
                                .frame(width: 5, height: 5)
                                .onTapGesture {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        currentDriveIndex = index
                                    }
                                }
                        }
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                }
                
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            driveManager.reloadDrives()
            withAnimation(.easeOut(duration: 0.2)) {
                isAnimated = true
            }
            setupTrackpadSwipe()
        }
        .onDisappear {
            removeTrackpadSwipe()
        }
        .onChange(of: driveManager.drives) {
            if currentDriveIndex >= driveManager.drives.count {
                currentDriveIndex = 0
            }
        }
    }
    
    // MARK: - Navigation & Trackpad Swipe
    
    private func previousDrive() {
        guard currentIndexIsValid(currentDriveIndex - 1) else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentDriveIndex -= 1
        }
    }
    
    private func nextDrive() {
        guard currentIndexIsValid(currentDriveIndex + 1) else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentDriveIndex += 1
        }
    }
    
    private func currentIndexIsValid(_ idx: Int) -> Bool {
        idx >= 0 && idx < driveManager.drives.count
    }
    
    private func setupTrackpadSwipe() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard driveManager.drives.count > 1 else { return event }
            
            if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) && abs(event.scrollingDeltaX) > 15 {
                let now = Date()
                if now.timeIntervalSince(lastSwipeTime) > 0.35 {
                    lastSwipeTime = now
                    if event.scrollingDeltaX < 0 {
                        nextDrive()
                    } else {
                        previousDrive()
                    }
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
}
// MARK: - Storage Drive Card View

private struct StorageDriveCardView: View {
    let drive: DriveItem
    let isAnimated: Bool
    
    @State private var showPopover = false
    @State private var isHovering = false
    @State private var isEjecting = false
    @State private var isEjectHovering = false
    @State private var ejectErrorMessage: String?
    @State private var details: StorageHardwareDetails?
    
    private var canEject: Bool {
        guard !drive.isStartup else { return false }
        let proto = drive.connectionProtocol.lowercased()
        let ejectableKeywords = [
            // Протоколы
            "usb", "thunderbolt", "sd", "firewire",
            "disk image",      // English
            "образ диска",     // Russian
            "image",           // "Disk Image" / "Image disque"
            "image disque",    // French
            "imagen de disco", // Spanish
            "immagine disco",  // Italian
            "image-datei",     // German
            "festplattenimage" // German
        ]
        return ejectableKeywords.contains { proto.contains($0) }
    }

    
    var body: some View {
        let percentValue = Double(drive.percentage) / 100.0
        
        let tintColor: Color = {
            if percentValue >= 0.90 { return .red }
            if percentValue >= 0.75 { return .orange }
            return .accentColor
        }()
        
        let formattedFS: String = {
            let upper = drive.fileSystem.uppercased()
            if upper.contains("EXTENDED") || upper.contains("HFS") {
                return "HFS+"
            } else if upper.contains("MS-DOS") || upper.contains("FAT32") {
                return "FAT32"
            }
            return upper
        }()
        
        VStack(spacing: 12) {
            Image(systemName: drive.symbolName)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .symbolRenderingMode(.hierarchical)
                .foregroundColor(.primary)
                .frame(width: 80, height: 80)
                .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
                .padding(.top, 4)
            
            VStack(spacing: 4) {
                let statusText: String = {
                    if drive.isStartup {
                        let startupLabel = NSLocalizedString("storage.startup_disk", comment: "")
                        return "\(startupLabel), \(drive.connectionProtocol)"
                    } else {
                        return drive.connectionProtocol
                    }
                }()
                
                Text("\(drive.name) (\(statusText))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                
                if let os = drive.osVersion, !os.isEmpty {
                    Text(os)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary.opacity(0.55))
                        .lineLimit(1)
                }
                
                Text("\(drive.size) (\(drive.available) \(NSLocalizedString("storage.available", comment: "")))")
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.85))
                    .lineLimit(1)
            }
            
            Text(formattedFS)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.primary.opacity(0.55))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
            
            VStack(spacing: 6) {
                ProgressView(value: min(percentValue, 1.0), total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(tintColor)
                    .frame(width: 245)
                
                Text(String(format: "%d%%", drive.percentage))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(.primary)
            }
            .padding(.bottom, 4)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.black.opacity(isHovering ? 0.14 : 0.08)))
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .stroke(Color.white.opacity(isHovering ? 0.15 : 0.05), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if canEject {
                Button(action: ejectDrive) {
                    Group {
                        if isEjecting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "eject.fill")
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                    .foregroundColor(isEjectHovering ? .black : .primary.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(isEjectHovering ? Color.white.opacity(0.92) : Color.white.opacity(0.08))
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(isEjectHovering ? 1.0 : 0.15), lineWidth: 1)
                    )
                    .shadow(color: isEjectHovering ? Color.white.opacity(0.6) : .clear, radius: 8, x: 0, y: 0)
                    .scaleEffect(isEjectHovering ? 1.1 : 1.0)
                    .animation(.easeOut(duration: 0.15), value: isEjectHovering)
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("storage.eject", comment: ""))
                .disabled(isEjecting)
                .onHover { hovering in
                    isEjectHovering = hovering
                }
                .padding(12)
            }
        }
        .shadow(color: Color.black.opacity(0.1), radius: 15, x: 0, y: 2)
        .scaleEffect(isHovering ? 1.01 : (isAnimated ? 1.0 : 0.95))
        .opacity(isAnimated ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onTapGesture {
            if details == nil {
                details = StorageHardwareInspector.inspect(mountPoint: drive.mountPoint)
            }
            showPopover.toggle()
        }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            DriveDetailsPopover(
                drive: drive,
                details: details ?? StorageHardwareInspector.inspect(mountPoint: drive.mountPoint)
            )
        }
        .alert(
            String(format: NSLocalizedString("storage.eject_error_title", comment: ""), drive.name),
            isPresented: Binding(
                get: { ejectErrorMessage != nil },
                set: { if !$0 { ejectErrorMessage = nil } }
            )
        ) {
            Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {
                ejectErrorMessage = nil
            }
        } message: {
            Text(ejectErrorMessage ?? "")
        }
    }
    
    private func ejectDrive() {
        isEjecting = true
        Task {
            do {
                try await StorageHardwareInspector.ejectVolume(at: drive.mountPoint)
                isEjecting = false
                HCDriveManager.shared.reloadDrives()
            } catch {
                isEjecting = false
                ejectErrorMessage = error.localizedDescription
            }
        }
    }
}
// MARK: - Popover Content

private struct DriveDetailsPopover: View {
    let drive: DriveItem
    let details: StorageHardwareDetails
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: drive.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 20, height: 20)
                
                Text(drive.name)
                    .font(.system(size: 13, weight: .bold))
            }
            
            Divider()
            
            let baseItems = buildBaseItems()
            if baseItems.isEmpty && details.hardwareItems.isEmpty {
                Text(NSLocalizedString("displays.no_additional_info", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            } else {
                detailsGrid(items: baseItems + details.hardwareItems)
            }
            
            if !details.smartItems.isEmpty {
                Divider()
                    .padding(.top, 2)
                
                HStack(spacing: 8) {
                    Image(systemName: "heart.text.square")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 20, height: 20)
                    
                    Text(drive.connectionProtocol == "USB" || drive.connectionProtocol == "SATA" ? "S.M.A.R.T." : "NVMe SMART")
                        .font(.system(size: 13, weight: .bold))
                }
                
                detailsGrid(items: details.smartItems)
            }
        }
        .padding(16)
        .frame(minWidth: 360, maxWidth: 460)
    }
    
    private func buildBaseItems() -> [StorageDetailItem] {
        [
            StorageDetailItem(key: NSLocalizedString("storage.key.mount_point", comment: ""), value: drive.mountPoint),
            StorageDetailItem(key: NSLocalizedString("storage.key.protocol", comment: ""), value: drive.connectionProtocol),
            StorageDetailItem(key: NSLocalizedString("storage.key.filesystem", comment: ""), value: drive.fileSystem)
        ]
    }
    
    @ViewBuilder
    private func detailsGrid(items: [StorageDetailItem]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            ForEach(items) { item in
                GridRow {
                    Text(localizeKey(item.key) + ":")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.trailing)
                    
                    Text(localizeValue(item.value))
                        .font(.system(size: 12))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.leading)
                }
            }
        }
    }
    
    private func localizeKey(_ raw: String) -> String {
        switch raw {
        case "BSD Name": return NSLocalizedString("storage.key.bsd_name", comment: "")
        case "Device Model": return NSLocalizedString("storage.key.device_model", comment: "")
        case "Vendor": return NSLocalizedString("gpu.key.vendor", comment: "")
        case "Bus Speed": return NSLocalizedString("storage.key.bus_speed", comment: "")
        case "Firmware": return NSLocalizedString("storage.key.firmware", comment: "")
        case "Serial Number": return NSLocalizedString("storage.key.serial_number", comment: "")
        case "TRIM Support": return NSLocalizedString("storage.key.trim", comment: "")
        case "Block Size": return NSLocalizedString("storage.key.block_size", comment: "")
        case "SMART Status": return NSLocalizedString("storage.key.smart_status", comment: "")
        case "Drive Life Remaining": return NSLocalizedString("storage.key.life_remaining", comment: "")
        case "Temperature": return NSLocalizedString("storage.key.temperature", comment: "")
        case "Data Read": return NSLocalizedString("storage.key.data_read", comment: "")
        case "Data Written": return NSLocalizedString("storage.key.data_written", comment: "")
        case "Power Cycles": return NSLocalizedString("storage.key.power_cycles", comment: "")
        case "Power On Hours": return NSLocalizedString("storage.key.power_on_hours", comment: "")
        default: return raw
        }
    }
    
    private func localizeValue(_ raw: String) -> String {
        switch raw {
        case "Yes": return NSLocalizedString("display.val.yes", comment: "")
        case "No": return NSLocalizedString("display.val.no", comment: "")
        case "Verified": return NSLocalizedString("storage.val.verified", comment: "")
        default: return raw
        }
    }
}

// MARK: CLASSIC APPKIT HOSTING CONTROLLER

class ViewControllerStorage: NSViewController {
    override func loadView() {
        let hostingView = NSHostingView(rootView: StorageView())
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        self.view = hostingView
        
        NSLayoutConstraint.activate([
            hostingView.topAnchor.constraint(equalTo: self.view.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
            hostingView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor)
        ])
    }
}

