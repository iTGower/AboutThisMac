//
//  BluetoothView.swift
//  About This Mac
//
//  Created by iTGemini on 01.12.2026.
//

import SwiftUI

struct BluetoothView: View {
    @StateObject private var viewModel = BluetoothViewModel()
    @State private var expandedDeviceId: String? = nil
    @State private var hoveredDeviceId: String? = nil
    @State private var isControllerAddressHidden = true
    @AppStorage("AboutThisMac.BluetoothControllerExpanded") private var isControllerExpanded = true
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    controllerCard
                    
                    if !viewModel.hasHardware {
                        noHardwareCard
                    } else {
                        if viewModel.devices.isEmpty {
                            emptyStateCard
                        } else {
                            ForEach(viewModel.devices) { device in
                                deviceRow(device)
                            }
                        }
                        if viewModel.isPoweredOn {
                            nearbyDevicesSection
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
        .onDisappear { viewModel.stopNearbyDiscovery() }
    }
    
    private var controllerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            controllerHeader
            if isControllerExpanded {
                controllerDetails
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.4))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var controllerHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if let btImage = NSImage(named: NSImage.bluetoothTemplateName) {
                    Image(nsImage: btImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 16, height: 16)
                        .foregroundColor(viewModel.isPoweredOn ? .accentColor : .secondary)
                }
                Text(NSLocalizedString("bluetooth.title", value: "Bluetooth", comment: ""))
                    .font(.system(size: 14, weight: .bold))
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { isControllerExpanded.toggle() }
            }

            if viewModel.hasHardware {
                Toggle("", isOn: Binding(
                    get: { viewModel.isPoweredOn },
                    set: { viewModel.setPower($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }

            if viewModel.isLoading {
                ProgressView().controlSize(.small).scaleEffect(0.75)
            } else {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.2)) { viewModel.refresh() }
                }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) { isControllerExpanded.toggle() }
            }) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.primary.opacity(0.25))
                    .rotationEffect(.degrees(isControllerExpanded ? 90 : 0))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var controllerDetails: some View {
        Divider().opacity(0.3)

        HStack {
            Text(NSLocalizedString("bluetooth.status", value: "Статус", comment: ""))
                .font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(statusIndicatorColor).frame(width: 8, height: 8)
                Text(statusText).font(.system(size: 12, weight: .medium))
            }
        }

        controllerAddressRow

        if let chipset = viewModel.controllerInfo.chipset, !chipset.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.chipset", value: "Чипсет", comment: ""), value: chipset)
        }
        if let transport = viewModel.controllerInfo.transport, !transport.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.transport", value: "Транспорт", comment: ""), value: transport)
        }
        if let usbPort = viewModel.controllerInfo.usbPortPath, !usbPort.isEmpty {
            usbPortRow(usbPort: usbPort)
        }
        if let btVersion = viewModel.controllerInfo.bluetoothVersion, !btVersion.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.version", value: "Версия Bluetooth", comment: ""), value: btVersion)
        }
        if let firmware = viewModel.controllerInfo.firmwareVersion, !firmware.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.firmware", value: "Прошивка", comment: ""), value: firmware)
        }
        if let ids = viewModel.controllerInfo.vendorProductIDs, !ids.isEmpty {
            if let vendorName = resolveBluetoothVendorName(from: ids) {
                controllerDetailRow(label: NSLocalizedString("bluetooth.manufacturer", value: "Производитель", comment: ""), value: vendorName)
            }
            controllerDetailRow(label: NSLocalizedString("bluetooth.device_id", value: "ID устройства", comment: ""), value: ids, monospaced: true)
        }
        if let servicesMask = viewModel.controllerInfo.servicesMask, !servicesMask.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.services_mask", value: "Маска служб", comment: ""), value: servicesMask, monospaced: true)
        }
        if let discoverable = viewModel.controllerInfo.discoverable, !discoverable.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.discoverable", value: "Видимость", comment: ""), value: discoverable)
        }
        if let lmpSub = viewModel.controllerInfo.lmpSubversion, !lmpSub.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.lmp_subversion", value: "Ревизия LMP", comment: ""), value: lmpSub, monospaced: true)
        }
        if let autoSeek = viewModel.controllerInfo.autoSeek, !autoSeek.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.auto_seek", value: "Автопоиск", comment: ""), value: autoSeek)
        }
        if let wake = viewModel.controllerInfo.wakeSupported, !wake.isEmpty {
            controllerDetailRow(label: NSLocalizedString("bluetooth.wake_supported", value: "Пробуждение", comment: ""), value: wake)
        }
        if let services = viewModel.controllerInfo.services, !services.isEmpty {
            HStack(alignment: .top, spacing: 24) {
                Text(NSLocalizedString("bluetooth.services", value: "Службы", comment: ""))
                    .font(.system(size: 12)).foregroundColor(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 16)
                BluetoothServicesBadgesView(servicesString: services)
            }
        }

        Divider().opacity(0.3)
        controllerActionButtons
    }

    private var controllerAddressRow: some View {
        HStack {
            Text(NSLocalizedString("bluetooth.controller_address", value: "MAC-адрес контроллера", comment: ""))
                .font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
            if viewModel.controllerAddress == "—" {
                Text("—").font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.primary.opacity(0.85))
            } else {
                HStack(spacing: 6) {
                    if isControllerAddressHidden {
                        Text(String(repeating: "•", count: 11)).font(.system(size: 12, weight: .medium)).foregroundColor(.primary.opacity(0.85))
                    } else {
                        Text(viewModel.controllerAddress).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.primary.opacity(0.85)).textSelection(.enabled)
                    }
                    Button(action: { isControllerAddressHidden.toggle() }) {
                        Image(systemName: isControllerAddressHidden ? "eye.slash" : "eye").font(.system(size: 11)).foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func usbPortRow(usbPort: String) -> some View {
        HStack(spacing: 6) {
            Text(NSLocalizedString("bluetooth.usb_port", value: "USB-порт", comment: "")).font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
            if let connector = viewModel.controllerInfo.usbConnectorType {
                let isInternal = (connector == 255)
                let statusTitle = isInternal ? NSLocalizedString("bluetooth.usb_internal", value: "Internal", comment: "") : NSLocalizedString("bluetooth.usb_external", value: "External", comment: "")
                let badgeColor: Color = isInternal ? .green : .orange
                Text("\(statusTitle) (\(connector))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(badgeColor)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(badgeColor.opacity(0.15)))
            }
            Text(usbPort).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(.primary.opacity(0.85)).textSelection(.enabled)
        }
    }

    private var controllerActionButtons: some View {
        HStack(spacing: 10) {
            Button { viewModel.restartBluetoothDaemon() } label: {
                HStack(spacing: 5) {
                    if viewModel.isRestartingDaemon { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.triangle.2.circlepath") }
                    Text(NSLocalizedString("bluetooth.restart_service", value: "Перезапустить службу", comment: ""))
                }
            }.controlSize(.small).disabled(viewModel.isRestartingDaemon)

            Button {
                if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
            } label: {
                Label(NSLocalizedString("bluetooth.open_settings", value: "Настройки Bluetooth", comment: ""), systemImage: "gear")
            }.controlSize(.small)
        }
    }

    private var statusIndicatorColor: Color {
        if !viewModel.hasHardware {
            return Color.orange.opacity(0.75)
        }
        return viewModel.isPoweredOn ? Color.green : Color.gray.opacity(0.6)
    }
    
    private var statusText: String {
        if !viewModel.hasHardware {
            return NSLocalizedString("bluetooth.not_found", value: "Не обнаружен", comment: "")
        }
        return viewModel.isPoweredOn
        ? NSLocalizedString("bluetooth.on", value: "Включён", comment: "")
        : NSLocalizedString("bluetooth.off", value: "Выключен", comment: "")
    }
    
    private func controllerDetailRow(label: String, value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium, design: monospaced ? .monospaced : .default))
                .foregroundColor(.primary.opacity(0.85))
                .textSelection(.enabled)
        }
    }
    
    private var noHardwareCard: some View {
        VStack(spacing: 6) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 20))
                .foregroundColor(.secondary)
            Text(NSLocalizedString("bluetooth.no_hardware_title", value: "Модуль Bluetooth не обнаружен", comment: ""))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary.opacity(0.85))
            Text(NSLocalizedString("bluetooth.no_hardware_subtitle", value: "Адаптер отсутствует или отключён в настройках BIOS", comment: ""))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.4))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
    

    private var nearbyDevicesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(NSLocalizedString("bluetooth.nearby_devices", value: "Устройства рядом", comment: ""))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                if viewModel.isScanningNearby {
                    ProgressView().controlSize(.small).scaleEffect(0.65)
                } else {
                    Button { viewModel.startNearbyDiscovery() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11)).foregroundColor(.secondary)
                    }.buttonStyle(.plain)
                }
            }
            .padding(.top, 6).padding(.horizontal, 4)

            if viewModel.nearbyDevices.isEmpty {
                HStack {
                    Spacer()
                    Text(viewModel.isScanningNearby
                        ? NSLocalizedString("bluetooth.scanning", value: "Поиск устройств рядом...", comment: "")
                        : NSLocalizedString("bluetooth.no_nearby", value: "Устройства рядом не найдены", comment: ""))
                        .font(.system(size: 11)).foregroundColor(.secondary)
                    Spacer()
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(NSColor.controlBackgroundColor).opacity(0.3)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.05), lineWidth: 1))
            } else {
                ForEach(viewModel.nearbyDevices) { nearby in
                    HStack(spacing: 10) {
                        Image(systemName: nearby.systemIconName).font(.system(size: 15)).foregroundColor(.secondary).frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nearby.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(nearby.deviceType).font(.system(size: 10)).foregroundColor(.secondary)
                                if let rssi = nearby.rssi {
                                    Text("• \(rssi) dBm").font(.system(size: 10)).foregroundColor(.secondary.opacity(0.8))
                                }
                            }
                        }
                        Spacer()
                        Button(NSLocalizedString("bluetooth.connect", value: "Подключить", comment: "")) {
                            viewModel.pairAndConnectNearbyDevice(nearby)
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(viewModel.busyDeviceIDs.contains(nearby.address))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(NSColor.controlBackgroundColor).opacity(0.4)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
                }
            }
        }
    }

    private var emptyStateCard: some View {
        HStack {
            Spacer()
            Text(NSLocalizedString("bluetooth.no_devices", value: "Нет сопряжённых устройств", comment: ""))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.4))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
    
    private func deviceRow(_ item: BluetoothDeviceItem) -> some View {
        let isExpanded = expandedDeviceId == item.id
        let isHovered = hoveredDeviceId == item.id
        
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedDeviceId = isExpanded ? nil : item.id
                }
            }) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: item.systemIconName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(item.isConnected ? .accentColor : .primary.opacity(0.45))
                        .frame(width: 24, height: 24, alignment: .center)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.primary)
                        
                        HStack(spacing: 4) {
                            Circle()
                                .fill(item.isConnected ? Color.green : Color.gray.opacity(0.6))
                                .frame(width: 8, height: 8)
                            Text(item.isConnected ? NSLocalizedString("bluetooth.connected", value: "Подключено", comment: "") : NSLocalizedString("bluetooth.disconnected", value: "Не подключено", comment: ""))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if let battery = item.batteryLevel, item.isConnected {
                        HStack(spacing: 4) {
                            Image(systemName: batteryIcon(for: battery))
                                .font(.system(size: 11))
                                .foregroundColor(battery <= 20 ? .red : .green)
                            Text(String(battery) + "%")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                        .padding(.trailing, 4)
                    }

                    if viewModel.isPoweredOn && item.address != "—" {
                        Button {
                            viewModel.toggleConnection(for: item)
                        } label: {
                            if viewModel.busyDeviceIDs.contains(item.address) {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text(item.isConnected
                                     ? NSLocalizedString("bluetooth.disconnect", value: "Отключить", comment: "")
                                     : NSLocalizedString("bluetooth.connect", value: "Подключить", comment: ""))
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.busyDeviceIDs.contains(item.address))
                        .zIndex(2)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.primary.opacity(0.25))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isExpanded {
                Divider()
                    .opacity(0.3)
                    .padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 6) {
                    BluetoothHiddenMACRow(
                        label: NSLocalizedString("bluetooth.mac_address", value: "MAC-адрес:", comment: ""),
                        value: item.address
                    )
                    infoRow(label: NSLocalizedString("bluetooth.device_type", value: "Тип устройства:", comment: ""), value: item.deviceType)
                    if let battery = item.batteryLevel {
                        infoRow(label: NSLocalizedString("bluetooth.battery", value: "Заряд батареи:", comment: ""), value: String(battery) + "%")
                    }
                    if let rssi = item.rssi {
                        infoRow(label: NSLocalizedString("bluetooth.rssi", value: "Сигнал (RSSI):", comment: ""), value: String(rssi) + " dBm")
                    }
                    if let firmware = item.firmwareVersion, !firmware.isEmpty {
                        infoRow(label: NSLocalizedString("bluetooth.firmware_colon", value: "Прошивка:", comment: ""), value: firmware)
                    }
                    if let ids = item.vendorProductIDs, !ids.isEmpty {
                        if let vendorName = resolveBluetoothVendorName(from: ids) {
                            infoRow(label: NSLocalizedString("bluetooth.manufacturer_colon", value: "Производитель:", comment: ""), value: vendorName)
                        }
                        infoRow(label: NSLocalizedString("bluetooth.device_id_colon", value: "ID устройства:", comment: ""), value: ids)
                    }

                    HStack {
                        Spacer()
                        Button(role: .destructive) {
                            let alert = NSAlert()
                            alert.messageText = String(
                                format: NSLocalizedString("bluetooth.forget_title", value: "Забыть устройство «%@»?", comment: ""),
                                item.name
                            )
                            alert.informativeText = NSLocalizedString(
                                "bluetooth.forget_message",
                                value: "Устройство будет удалено из списка «Мои устройства» и отключено от этого Mac.",
                                comment: ""
                            )
                            alert.alertStyle = .warning
                            alert.addButton(withTitle: NSLocalizedString("bluetooth.forget_confirm", value: "Забыть устройство", comment: ""))
                            alert.addButton(withTitle: NSLocalizedString("common.cancel", value: "Отмена", comment: ""))
                            if alert.runModal() == .alertFirstButtonReturn {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    viewModel.forgetDevice(item)
                                }
                            }
                        } label: {
                            Label(
                                NSLocalizedString("bluetooth.forget_device", value: "Забыть это устройство...", comment: ""),
                                systemImage: "trash"
                            )
                            .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(.red)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.01))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(isHovered ? 0.8 : 0.4))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(isHovered ? 0.12 : 0.06), lineWidth: 1)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                hoveredDeviceId = hovering ? item.id : nil
            }
        }
    }
    
    private func infoRow(label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.85))
                .textSelection(.enabled)
            Spacer()
        }
    }
    
    private func batteryIcon(for level: Int) -> String {
        switch level {
        case 0...15: return "battery.0percent"
        case 16...35: return "battery.25percent"
        case 36...65: return "battery.50percent"
        case 66...85: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

private struct BluetoothHiddenMACRow: View {
    let label: String
    let value: String
    @State private var isHidden = true
    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 130, alignment: .leading)
            if value == "—" {
                Text("—")
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.85))
            } else {
                HStack(spacing: 6) {
                    if isHidden {
                        Text(String(repeating: "•", count: 11))
                            .font(.system(size: 11))
                            .foregroundColor(.primary.opacity(0.85))
                    } else {
                        Text(value)
                            .font(.system(size: 11))
                            .foregroundColor(.primary.opacity(0.85))
                            .textSelection(.enabled)
                    }
                    Button(action: { isHidden.toggle() }) {
                        Image(systemName: isHidden ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
        }
    }
}

private struct BluetoothServicesBadgesView: View {
    let servicesString: String

    private var profiles: [String] {
        servicesString.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var body: some View {
        let items = profiles
        VStack(alignment: .trailing, spacing: 4) {
            ForEach(0..<((items.count + 4) / 5), id: \.self) { rowIndex in
                let start = rowIndex * 5
                let end = min(start + 5, items.count)
                HStack(spacing: 4) {
                    ForEach(items[start..<end], id: \.self) { profile in
                        Text(profile)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.85))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                            .help(Self.tooltip(for: profile))
                    }
                }
            }
        }
    }

    private static func tooltip(for profile: String) -> String {
        switch profile.uppercased() {
        case "HFP": return NSLocalizedString("bluetooth.tip.hfp", value: "HFP (Hands-Free Profile) — громкая связь, микрофон гарнитуры и управление вызовами", comment: "")
        case "AVRCP": return NSLocalizedString("bluetooth.tip.avrcp", value: "AVRCP (Audio/Video Remote Control Profile) — управление воспроизведением (пауза, треки, громкость)", comment: "")
        case "A2DP": return NSLocalizedString("bluetooth.tip.a2dp", value: "A2DP (Advanced Audio Distribution Profile) — передача стереозвука высокого качества", comment: "")
        case "HID": return NSLocalizedString("bluetooth.tip.hid", value: "HID (Human Interface Device) — подключение клавиатур, мышей, трекпадов и геймпадов", comment: "")
        case "LEA": return NSLocalizedString("bluetooth.tip.lea", value: "LEA (LE Audio) — энергоэффективная передача звука по Bluetooth Low Energy", comment: "")
        case "AACP": return NSLocalizedString("bluetooth.tip.aacp", value: "AACP (Apple Accessory Control Protocol) — протокол Apple для AirPods и аксессуаров", comment: "")
        case "GATT": return NSLocalizedString("bluetooth.tip.gatt", value: "GATT (Generic Attribute Profile) — обмен данными и телеметрией с устройствами Bluetooth LE", comment: "")
        case "SERIALPORT", "SPP": return NSLocalizedString("bluetooth.tip.spp", value: "SerialPort / SPP — эмуляция последовательного COM-порта для передачи данных", comment: "")
        case "SCO": return NSLocalizedString("bluetooth.tip.sco", value: "SCO (Synchronous Connection-Oriented) — синхронный голосовой канал для звонков", comment: "")
        case "BRAILLE": return NSLocalizedString("bluetooth.tip.braille", value: "Braille — поддержка тактильных дисплеев Брайля для универсального доступа", comment: "")
        case "PAN": return NSLocalizedString("bluetooth.tip.pan", value: "PAN (Personal Area Networking) — передача сетевого трафика и режим модема", comment: "")
        case "MAP": return NSLocalizedString("bluetooth.tip.map", value: "MAP (Message Access Profile) — синхронизация сообщений и уведомлений", comment: "")
        case "PBAP": return NSLocalizedString("bluetooth.tip.pbap", value: "PBAP (Phone Book Access Profile) — доступ к контактам и журналу вызовов", comment: "")
        case "OPP": return NSLocalizedString("bluetooth.tip.opp", value: "OPP (Object Push Profile) — передача файлов и визитных карточек", comment: "")
        default: return String(format: NSLocalizedString("bluetooth.tip.default", value: "Профиль Bluetooth: %@", comment: ""), profile)
        }
    }
}
