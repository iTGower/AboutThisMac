//
//  USBView.swift
//  About This Mac
//
//  Created by iTGemini on 22.12.2026.
//

import SwiftUI

struct USBView: View {
    @StateObject private var viewModel = USBViewModel()
    @State private var expandedDeviceId: String? = nil
    @State private var hoveredDeviceId: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    controllersCard

                    if let msg = viewModel.statusMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                            Text(msg).font(.system(size: 12))
                            Spacer()
                            Button { viewModel.statusMessage = nil } label: {
                                Image(systemName: "xmark").font(.caption2)
                            }.buttonStyle(.plain)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.green.opacity(0.12)))
                    }

                    if viewModel.devices.isEmpty {
                        emptyStateCard
                    } else {
                        ForEach(viewModel.devices) { device in
                            USBDeviceRowCard(
                                device: device,
                                isExpanded: expandedDeviceId == device.id,
                                isHovered: hoveredDeviceId == device.id,
                                onToggle: {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        expandedDeviceId = (expandedDeviceId == device.id) ? nil : device.id
                                    }
                                },
                                onEject: { path in viewModel.ejectVolume(at: path) }
                            )
                            .onHover { hovered in
                                hoveredDeviceId = hovered ? device.id : nil
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { viewModel.refresh() }
    }

    private var controllersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.accentColor)

                Text(NSLocalizedString("usb.title", value: "USB", comment: ""))
                    .font(.system(size: 14, weight: .bold))

                Spacer()

                Text("\(viewModel.devices.count)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))

                if viewModel.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { viewModel.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !viewModel.controllers.isEmpty {
                Divider().opacity(0.3)
                ForEach(viewModel.controllers) { ctrl in
                    HStack(spacing: 8) {
                        Text(ctrl.name)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        if !ctrl.pciVendorID.isEmpty || !ctrl.pciDeviceID.isEmpty {
                            Text("\(ctrl.pciVendorID):\(ctrl.pciDeviceID)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        if !ctrl.busNumber.isEmpty {
                            Text("Bus \(ctrl.busNumber)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var emptyStateCard: some View {
        VStack(spacing: 6) {
            Text(NSLocalizedString("usb.empty", value: "Внешние USB-устройства не подключены", comment: ""))
                .font(.system(size: 13))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct USBDeviceRowCard: View {
    let device: USBDeviceItem
    let isExpanded: Bool
    let isHovered: Bool
    var onToggle: () -> Void
    var onEject: (String) -> Void
    @State private var showSerial = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: device.systemIconName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.accentColor)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        Circle().fill(Color.green).frame(width: 7, height: 7)
                        Text(device.manufacturer.isEmpty ? device.busName : device.manufacturer)
                            .font(.system(size: 11)).foregroundColor(.secondary)
                        if !device.speed.isEmpty {
                            Text("· \(device.speed)")
                                .font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()

                if let mountPath = device.mountPath {
                    Button { onEject(mountPath) } label: {
                        Label(NSLocalizedString("usb.eject", value: "Извлечь", comment: ""), systemImage: "eject.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .contentShape(Rectangle())
            .onTapGesture { onToggle() }

            if isExpanded {
                Divider().opacity(0.3)
                detailRow(NSLocalizedString("usb.bus", value: "Шина", comment: ""), device.busName)
                if let usbPort = device.usbPortPath, !usbPort.isEmpty {
                    HStack(spacing: 6) {
                        Text(NSLocalizedString("usb.port", value: "USB-порт", comment: ""))
                            .font(.system(size: 12)).foregroundColor(.secondary)
                        Spacer()
                        if let connector = device.usbConnectorType {
                            let isInternal = (connector == 255)
                            let label: String = {
                                switch connector {
                                case 255: return NSLocalizedString("usb.port.internal", value: "Внутренний", comment: "")
                                case 0: return "Type-A"
                                case 3, 8, 9, 10: return "USB-C"
                                default: return NSLocalizedString("usb.port.external", value: "Внешний", comment: "")
                                }
                            }()
                            Text("\(label) (\(connector))")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(isInternal ? .green : .orange)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill((isInternal ? Color.green : Color.orange).opacity(0.15)))
                        }
                        Text(usbPort)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                detailRow("Vendor / Product ID", device.vendorProductDisplay)
                if !device.speed.isEmpty { detailRow(NSLocalizedString("usb.speed", value: "Скорость", comment: ""), device.speed) }
                if !device.locationID.isEmpty { detailRow(NSLocalizedString("usb.location", value: "Расположение", comment: ""), device.locationID) }
                if !device.bcdDevice.isEmpty { detailRow(NSLocalizedString("usb.version", value: "Версия прошивки", comment: ""), device.bcdDevice) }
                if !device.currentRequired.isEmpty {
                    let avail = device.currentAvailable.isEmpty ? "" : " / \(device.currentAvailable)"
                    detailRow(NSLocalizedString("usb.power", value: "Питание", comment: ""), "\(device.currentRequired)\(avail)")
                }
                if !device.extraCurrent.isEmpty { detailRow(NSLocalizedString("usb.extra_power", value: "Доп. ток", comment: ""), device.extraCurrent) }
                if let vol = device.volumeName, !vol.isEmpty { detailRow(NSLocalizedString("usb.volume", value: "Том", comment: ""), vol) }
                if !device.serialNumber.isEmpty {
                    HStack(spacing: 6) {
                        Text(NSLocalizedString("usb.serial", value: "Серийный номер", comment: ""))
                            .font(.system(size: 12)).foregroundColor(.secondary)
                        Spacer()
                        Text(showSerial ? device.serialNumber : String(repeating: "•", count: 11))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .textSelection(.enabled)
                        Button { showSerial.toggle() } label: {
                            Image(systemName: showSerial ? "eye.slash" : "eye")
                                .font(.system(size: 11)).foregroundColor(.secondary)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isHovered ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium, design: .monospaced)).textSelection(.enabled)
        }
    }
}
