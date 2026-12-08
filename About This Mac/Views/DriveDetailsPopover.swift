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
    
    @State private var efiInfo: EFIPartitionInfo?
    @State private var isProcessingEFI = false
    @State private var efiError: String?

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

            detailsGrid(items: baseItems + (cachedDetails?.hardwareItems ?? []))

            if let smartItems = cachedDetails?.smartItems, !smartItems.isEmpty {
                Divider()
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
            
            // EFI partition control block (shown only if the disk contains an EFI partition)
            if let efi = efiInfo {
                Divider()
                    .padding(.top, 2)
                
                HStack(spacing: 8) {
                    Image(systemName: "internaldrive.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    
                    Text("EFI (\(efi.bsdName))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    if efi.isMounted, let mountPath = efi.mountPoint {
                        Button {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: mountPath)
                        } label: {
                            Image(systemName: "folder")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help(NSLocalizedString("storage.efi.open_finder", comment: ""))
                    }
                    
                    Button(action: { toggleEFI(efi) }) {
                        HStack(spacing: 4) {
                            if isProcessingEFI {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            Text(NSLocalizedString(efi.isMounted ? "storage.efi.unmount" : "storage.efi.mount", comment: ""))
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isProcessingEFI)
                }
                
                if let efiError {
                    Text(efiError)
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 340, maxWidth: 420)
        .task {
            let mountPoint = drive.mountPoint
            
            // Checking for the presence of an EFI partition on this disk
            let foundEFI = await Task.detached(priority: .userInitiated) {
                StorageHardwareInspector.findEFIPartition(forMountPoint: mountPoint)
            }.value
            efiInfo = foundEFI
            
            guard cachedDetails == nil else { return }
            let details = await Task.detached(priority: .userInitiated) {
                StorageHardwareInspector.inspect(mountPoint: mountPoint)
            }.value
            cachedDetails = details
        }
    }
    
    private func toggleEFI(_ currentEFI: EFIPartitionInfo) {
        guard !isProcessingEFI else { return }
        isProcessingEFI = true
        efiError = nil
        let mountPoint = drive.mountPoint
        
        Task {
            do {
                if currentEFI.isMounted {
                    try await StorageHardwareInspector.unmountEFI(bsdName: currentEFI.bsdName)
                } else {
                    try await StorageHardwareInspector.mountEFI(bsdName: currentEFI.bsdName)
                }
                efiInfo = await Task.detached(priority: .userInitiated) {
                    StorageHardwareInspector.findEFIPartition(forMountPoint: mountPoint)
                }.value
            } catch is CancellationError {
            } catch {
                efiError = error.localizedDescription
            }
            isProcessingEFI = false
        }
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
}

