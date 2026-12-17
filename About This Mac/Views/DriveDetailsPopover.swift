//
//  DriveDetailsPopover.swift
//  About This Mac
//
//  Created by iTGemini on 08.12.2026.
//

import AppKit
import SwiftUI

// MARK: - Popover Content

struct DriveDetailsPopover: View {
    let drive: DriveItem
    @Binding var cachedDetails: StorageHardwareDetails?
    @Environment(\.dismiss) private var dismiss
    @State private var efiInfo: EFIPartitionInfo?
    @State private var isProcessingEFI = false
    @State private var efiError: String?
    @State private var showFolders = false
    @State private var largeFolders: [FolderSizeItem]?
    @State private var isScanningFolders = false
    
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
                .opacity(0)
            detailsGrid(items: baseItems + (cachedDetails?.hardwareItems ?? []))
            
            if let smartItems = cachedDetails?.smartItems, !smartItems.isEmpty {
                Divider()
                    .opacity(0)
                    .padding(.top, 2)
                
                HStack(spacing: 8) {
                    Image(systemName: "heart.text.square")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 20, height: 20)
                    
                    Text(drive.connectionProtocol == "USB" || drive.connectionProtocol == "SATA" ? "S.M.A.R.T." : "NVMe SMART")
                        .font(.system(size: 13, weight: .bold))
                }
                
                detailsGrid(items: smartItems)
            }
            
            if cachedDetails == nil {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(NSLocalizedString("loading.data.message", comment: ""))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            
            Divider()
                .opacity(0)
                .padding(.top, 2)
            
            if let efi = efiInfo {
                Divider()
                    .opacity(0)
                HStack(spacing: 6) {
                    Text("EFI (\(efi.bsdName))").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(.secondary)
                    if let oc = efi.openCoreVersion {
                        Text(oc).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(.green)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color.green.opacity(0.15)))
                    }
                    Spacer()
                    if let cfg = efi.configPlistPath {
                        Button("config.plist") { NSWorkspace.shared.open(URL(fileURLWithPath: cfg)) }.controlSize(.small)
                    }
                    Button(efi.isMounted ? NSLocalizedString("storage.unmount_efi", value: "Отмонтировать EFI", comment: "") : NSLocalizedString("storage.mount_efi", value: "Смонтировать EFI", comment: "")) { toggleEFI(efi) }
                        .controlSize(.small).disabled(isProcessingEFI)
                }
            }
            if showFolders {
                Divider()
                    .opacity(0)
                if isScanningFolders { ProgressView().controlSize(.small) }
                else if let folders = largeFolders {
                    ForEach(folders) { f in
                        HStack {
                            Text(f.name).font(.system(size: 11)).lineLimit(1)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: Int64(f.bytes), countStyle: .file)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                            Button { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: f.id) } label: { Image(systemName: "arrow.up.forward.square").font(.system(size: 10)) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack {
                Button(showFolders ? NSLocalizedString("storage.hide_folders", value: "Скрыть папки", comment: "") : NSLocalizedString("storage.large_folders", value: "Крупные папки", comment: "")) {
                    showFolders.toggle(); if showFolders && largeFolders == nil { scanFolders() }
                }.buttonStyle(.bordered).controlSize(.small)
                Spacer()
                Button(action: openDiskUtility) {
                    Label(NSLocalizedString("storage.open_disk_utility", value: "Open Disk Utility…", comment: ""), systemImage: "wrench.and.screwdriver").font(.system(size: 11, weight: .medium))
                }.buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(16)
        .frame(minWidth: 340, maxWidth: 420)
        .task {
            let mountPoint = drive.mountPoint
            guard cachedDetails == nil else { return }
            let details = await Task.detached(priority: .userInitiated) {
                StorageHardwareInspector.inspect(mountPoint: mountPoint)
            }.value
            cachedDetails = details
            efiInfo = await Task.detached(priority: .utility) { StorageHardwareInspector.efiPartition(forMountPoint: mountPoint) }.value
        }
    }
    
    private func openDiskUtility() {
        dismiss()
        let bundleID = "com.apple.DiskUtility"
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        let fallbackURL = URL(fileURLWithPath: "/System/Applications/Utilities/Disk Utility.app")
        NSWorkspace.shared.openApplication(at: fallbackURL, configuration: NSWorkspace.OpenConfiguration())
    }
    
    private var baseItems: [StorageDetailItem] {
        [
            StorageDetailItem(key: NSLocalizedString("storage.key.mount_point", value: "Mount Point", comment: ""), value: drive.mountPoint),
            StorageDetailItem(key: NSLocalizedString("storage.key.filesystem", value: "File System", comment: ""), value: drive.fileSystem),
            StorageDetailItem(key: NSLocalizedString("storage.key.protocol", value: "Protocol", comment: ""), value: drive.connectionProtocol)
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
                        .gridColumnAlignment(.trailing)
                    
                    Text(localizeValue(item.value))
                        .font(.system(size: 12))
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .gridColumnAlignment(.leading)
                }
            }
        }
    }
    
    // MARK: - Localization Helpers
    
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
        case "Medium Type": return NSLocalizedString("storage.key.medium_type", comment: "")
        case "Location": return NSLocalizedString("storage.key.location", comment: "")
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
        if raw.hasSuffix(" Bytes") {
            let number = raw.replacingOccurrences(of: " Bytes", with: "")
            return "\(number) \(NSLocalizedString("storage.val.bytes", value: "байт", comment: ""))"
        }
        switch raw {
        case "Yes": return NSLocalizedString("display.val.yes", comment: "")
        case "No": return NSLocalizedString("display.val.no", comment: "")
        case "Verified": return NSLocalizedString("storage.val.verified", comment: "")
        default: return raw
        }
    }
    
    private func toggleEFI(_ efi: EFIPartitionInfo) { guard !isProcessingEFI else { return }; isProcessingEFI = true; let mp = drive.mountPoint; Task { try? await StorageHardwareInspector.toggleEFI(bsdName: efi.bsdName, mount: !efi.isMounted); efiInfo = await Task.detached(priority: .utility) { StorageHardwareInspector.efiPartition(forMountPoint: mp) }.value; isProcessingEFI = false } }
    private func scanFolders() { guard !isScanningFolders else { return }; isScanningFolders = true; let mp = drive.mountPoint; Task { largeFolders = await Task.detached(priority: .userInitiated) { StorageHardwareInspector.topLargestFolders(atMountPoint: mp) }.value; isScanningFolders = false } }
}
