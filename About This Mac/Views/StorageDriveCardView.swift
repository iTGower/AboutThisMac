//
//  StorageDriveCardView.swift
//  About This Mac
//
//  Created by iTGemini on 08.11.2026.
//

import SwiftUI

// MARK: - Storage Drive Card

struct StorageDriveCardView: View {
    let drive: DriveItem
    let isAnimated: Bool
    @Binding var cachedDetails: StorageHardwareDetails?
    
    @State private var showPopover = false
    @State private var isHovering = false
    @State private var isEjecting = false
    @State private var ejectError: String?
    @State private var telemetry: SmartDriveTelemetry?
    
    private var percentValue: Double {
        Double(drive.percentage) / 100.0
    }
    
    private var tintColor: Color {
        if percentValue >= 0.90 { return .red }
        if percentValue >= 0.75 { return .orange }
        return .accentColor
    }
    
    private var formattedFS: String {
        let upper = drive.fileSystem.uppercased()
        if upper.contains("EXTENDED") || upper.contains("HFS") {
            return "HFS+"
        } else if upper.contains("MS-DOS") || upper.contains("FAT32") {
            return "FAT32"
        }
        return upper
    }
    
    private var statusText: String {
        if drive.isStartup {
            let startupLabel = NSLocalizedString("storage.startup_disk", comment: "")
            return "\(startupLabel), \(drive.connectionProtocol)"
        }
        return drive.connectionProtocol
    }
    
    private var canEject: Bool {
        guard !drive.isStartup else { return false }
        return drive.isDiskImage || StorageHardwareInspector.isEjectable(mountPoint: drive.mountPoint)
    }
    
    var body: some View {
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
                Text("\(drive.name) (\(statusText))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                
                if let os = drive.osVersion, !os.isEmpty {
                    Text(os)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.45))
                        .lineLimit(1)
                }
                
                Text("\(drive.size) (\(drive.available) \(NSLocalizedString("storage.available", comment: "")))")
                    .font(.system(size: 12))
                    .foregroundColor(.primary.opacity(0.8))
                    .lineLimit(1)
            }
            
            HStack(spacing: 6) {
                Text(formattedFS)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.primary.opacity(0.45))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
            }
            
            VStack(spacing: 6) {
                ProgressView(value: min(percentValue, 1.0), total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(tintColor)
                    .frame(width: 245)
                
                Text(String(format: "%d%%", drive.percentage))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(.primary.opacity(0.75))
            }
            .padding(.bottom, 4)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .background(
            .ultraThinMaterial,
            in: RoundedRectangle(cornerRadius: 15)
        )
        .background(
            RoundedRectangle(cornerRadius: 15)
                .fill(Color.black.opacity(isHovering ? 0.14 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .stroke(Color.white.opacity(isHovering ? 0.15 : 0.05), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if canEject {
                EjectButton(isEjecting: isEjecting, action: ejectDrive)
                    .padding(10)
            }
        }
        .shadow(color: Color.black.opacity(0.1), radius: 15, x: 0, y: 2)
        .scaleEffect(isHovering ? 1.01 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .opacity(isAnimated ? 1 : 0)
        .scaleEffect(isAnimated ? 1 : 0.95)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointerStyle(.link)
        .help(NSLocalizedString("storage.card_tooltip", value: "Нажмите или ⌥↵ для подробностей", comment: "Storage card details tooltip"))
        .onTapGesture {
            showPopover.toggle()
        }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            DriveDetailsPopover(drive: drive, cachedDetails: $cachedDetails)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .toggleCarouselItemPopover),
            perform: handlePopoverToggle
        )
        .onReceive(
            NotificationCenter.default.publisher(for: .closeCarouselItemPopover),
            perform: handlePopoverClose
        )
        .task(id: drive.mountPoint) {
            guard !drive.isDiskImage else { return }
            let mp = drive.mountPoint
            while !Task.isCancelled {
                let res = await Task.detached(priority: .utility) { StorageHardwareInspector.liveSmartTelemetry(forMountPoint: mp, forceRefresh: true) }.value
                if let res { telemetry = res }
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
        }
        .alert(
            String(format: NSLocalizedString("storage.eject_error_title", comment: ""), drive.name),
            isPresented: Binding(get: { ejectError != nil }, set: { if !$0 { ejectError = nil } })
        ) {
        } message: {
            Text(ejectError ?? "")
        }
    }
    
    // MARK: - Helpers
    
    private func handlePopoverToggle(_ notification: Notification) {
        if let targetID = notification.object as? String, targetID == "drive-\(drive.id)" {
            showPopover.toggle()
        }
    }
    
    private func handlePopoverClose(_ notification: Notification) {
        if showPopover {
            showPopover = false
        }
    }
    
    private func ejectDrive() {
        guard !isEjecting else { return }
        isEjecting = true
        showPopover = false
        Task {
            do {
                try await StorageHardwareInspector.ejectVolume(at: drive.mountPoint)
                HCDriveManager.shared.reloadDrives()
            } catch {
                ejectError = error.localizedDescription
            }
            isEjecting = false
        }
    }
}

// MARK: - Eject Button

private struct EjectButton: View {
    let isEjecting: Bool
    let action: () -> Void
    @State private var isHovering = false
    
    var body: some View {
        Button(action: action) {
            Group {
                if isEjecting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "eject.fill")
                        .font(.system(size: 12, weight: .bold))
                }
            }
            .foregroundColor(isHovering ? .black : .primary.opacity(0.75))
            .frame(width: 28, height: 28)
            .background(
                Circle()
                    .fill(isHovering ? Color.white.opacity(0.92) : Color.white.opacity(0.08))
            )
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(isHovering ? 1.0 : 0.15), lineWidth: 1)
            )
            .shadow(color: isHovering ? Color.white.opacity(0.6) : .clear, radius: 8, x: 0, y: 0)
            .scaleEffect(isHovering ? 1.1 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isHovering)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isEjecting)
        .help(NSLocalizedString("storage.eject", comment: ""))
        .onHover { isHovering = $0 }
    }
}
