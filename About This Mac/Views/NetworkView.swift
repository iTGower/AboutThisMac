//
//  NetworkView.swift
//  About This Mac
//
//  Created by iTGemini on 26.11.2026.
//

import SwiftUI
import Charts

struct NetworkView: View {
    @StateObject private var viewModel = NetworkViewModel()
    @StateObject private var diag = NetworkDiagnosticsService()

    private var primaryRouter: String {
        viewModel.interfaces.first(where: { $0.routerAddress != "—" && !$0.routerAddress.isEmpty })?.routerAddress ?? "—"
    }
    @State private var expandedInterfaceId: UUID? = nil
    @State private var hoveredInterfaceId: UUID? = nil
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    NetworkTrafficCardView(
                        downloadSpeed: viewModel.downloadSpeedBytes,
                        uploadSpeed: viewModel.uploadSpeedBytes,
                        history: viewModel.trafficHistory
                    )

                    NetworkDiagnosticsCardView(diag: diag)
                    
                    ForEach(viewModel.interfaces) { item in
                        networkRow(item)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { diag.start(routerIP: primaryRouter) }
        .onDisappear { diag.stop() }
        .onChange(of: primaryRouter) { _, newValue in diag.updateRouter(newValue) }
    }
    
    private func networkRow(_ item: NetworkInterfaceItem) -> some View {
        let isExpanded = expandedInterfaceId == item.id
        let isConnected = item.ipAddress != NSLocalizedString("network.disconnected", comment: "Disconnected status")
        let isHovered = hoveredInterfaceId == item.id
        
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isExpanded {
                        expandedInterfaceId = nil
                    } else {
                        expandedInterfaceId = item.id
                    }
                }
            }) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: item.systemIconName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(isConnected ? .accentColor : .primary.opacity(0.45))
                        .frame(width: 24, height: 24, alignment: .center)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.primary)
                            
                            if item.name != item.bsdName && !item.name.contains("(\(item.bsdName))") {
                                Text("(\(item.bsdName))")
                                    .font(.system(size: 11))
                                    .foregroundColor(.primary.opacity(0.4))
                            }
                        }
                        
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isConnected ? Color.green : Color.gray.opacity(0.6))
                                .frame(width: 8, height: 8)
                            
                            Text(isConnected ? NSLocalizedString("network.connected_status", comment: "") : NSLocalizedString("network.disconnected", comment: ""))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Spacer()
                    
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
            // Technical data section
            if isExpanded && isConnected {
                Divider()
                    .opacity(0.3)
                    .padding(.horizontal, 12)
                
                VStack(alignment: .leading, spacing: 6) {
                    if let controller = item.controller, !controller.isEmpty {
                        infoRow(
                            label: NSLocalizedString("network.controller", value: "Контроллер:", comment: ""),
                            value: controller
                        )
                    }
                    
                    if let driver = item.driver, !driver.isEmpty {
                        HStack(spacing: 8) {
                            Text(NSLocalizedString("network.driver", value: "Драйвер:", comment: ""))
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: 140, alignment: .leading)
                            
                            Text(driver)
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.85))
                                .textSelection(.enabled)
                            
                            if let isBuiltIn = item.isBuiltIn {
                                Text(isBuiltIn ? "Built-in" : "External")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(isBuiltIn ? .green : .orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        Capsule()
                                            .fill((isBuiltIn ? Color.green : Color.orange).opacity(0.15))
                                    )
                            }
                            Spacer()
                        }
                    }
                    
                    if item.linkSpeed != "—" {
                        infoRow(
                            label: NSLocalizedString("network.link_speed", value: "Скорость соединения:", comment: ""),
                            value: item.linkSpeed
                        )
                    }
                    
                    infoRow(
                        label: NSLocalizedString("network.ip_address", value: "IP-адрес:", comment: ""),
                        value: item.ipAddress
                    )
                    
                    if item.subnetMask != "—" {
                        infoRow(
                            label: NSLocalizedString("network.subnet_mask", value: "Маска подсети:", comment: ""),
                            value: item.subnetMask
                        )
                    }
                    
                    if item.routerAddress != "—" {
                        infoRow(
                            label: NSLocalizedString("network.router", value: "Маршрутизатор:", comment: ""),
                            value: item.routerAddress
                        )
                    }
                    
                    if item.dnsServers != "—" && !item.dnsServers.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Text(NSLocalizedString("network.dns", value: "DNS-серверы:", comment: ""))
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: 140, alignment: .leading)
                            
                            Text(item.dnsServers)
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.85))
                                .textSelection(.enabled)
                        }
                    }
                    
                    if item.ipv6Address != "—" {
                        HiddenValueRow(
                            label: NSLocalizedString("network.ipv6_address", value: "Адрес IPv6:", comment: ""),
                            value: item.ipv6Address,
                            labelWidth: 140
                        )
                    }
                    
                    if item.macAddress != "—" {
                        HiddenValueRow(
                            label: NSLocalizedString("network.mac_address", value: "MAC-адрес:", comment: ""),
                            value: item.macAddress,
                            labelWidth: 140
                        )
                    }
                    
                    if let ssid = item.wifiSSID, !ssid.isEmpty {
                        infoRow(
                            label: NSLocalizedString("network.wifi_ssid", value: "Сеть Wi-Fi:", comment: ""),
                            value: ssid
                        )
                    }
                    if let phyMode = item.wifiPhyMode, !phyMode.isEmpty {
                        infoRow(
                            label: NSLocalizedString("network.wifi_phymode", value: "Режим PHY:", comment: ""),
                            value: phyMode
                        )
                    }
                    if let channel = item.wifiChannel, !channel.isEmpty {
                        let channelText = (item.wifiCountryCode != nil) ? "\(channel) (\(item.wifiCountryCode!))" : channel
                        infoRow(
                            label: NSLocalizedString("network.wifi_channel", value: "Канал:", comment: ""),
                            value: channelText
                        )
                    }
                    if let signalNoise = item.wifiSignalNoise, !signalNoise.isEmpty {
                        infoRow(
                            label: NSLocalizedString("network.wifi_signal", value: "Сигнал / Шум:", comment: ""),
                            value: signalNoise
                        )
                    }
                    if let txRate = item.wifiTxRate, !txRate.isEmpty {
                        infoRow(
                            label: NSLocalizedString("network.wifi_txrate", value: "Скорость передачи:", comment: ""),
                            value: txRate
                        )
                    }
                    if let airDrop = item.isAirDropSupported {
                        HStack(spacing: 8) {
                            Text("AirDrop / AWDL:")
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(width: 140, alignment: .leading)
                            
                            Text(airDrop
                                 ? NSLocalizedString("network.airdrop_supported", value: "Поддерживается", comment: "")
                                 : NSLocalizedString("network.airdrop_unsupported", value: "Не поддерживается", comment: ""))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(airDrop ? .green : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill((airDrop ? Color.green : Color.secondary).opacity(0.15))
                            )
                            Spacer()
                        }
                    }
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
                if hovering {
                    hoveredInterfaceId = item.id
                } else {
                    hoveredInterfaceId = nil
                }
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
                .frame(width: 140, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.85))
                .textSelection(.enabled)
            Spacer()
        }
    }
}

private struct HiddenValueRow: View {
    let label: String
    let value: String
    let labelWidth: CGFloat
    @State private var isHidden = true
    
    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: labelWidth, alignment: .leading)
            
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
            
            Spacer()
        }
    }
}

struct NetworkTrafficCardView: View {
    let downloadSpeed: Double
    let uploadSpeed: Double
    let history: [NetworkTrafficPoint]
    private var maxSpeed: Double {
        max(history.map { $0.speedBytesPerSec }.max() ?? 1024, 1024)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.accentColor)
                Text(NSLocalizedString("network.title", value: "Сеть", comment: ""))
                    .font(.system(size: 14, weight: .bold))
            }
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.cyan)
                    .frame(width: 7, height: 7)
                Text(NSLocalizedString("network.download", value: "Загрузка", comment: ""))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer()
                Text(formatSpeed(downloadSpeed))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
            }
            Chart(history) { point in
                let isDownload = point.direction == "Download"
                let lineColor = isDownload ? Color.cyan : Color.orange
                AreaMark(
                    x: .value("Time", point.time),
                    y: .value("Speed", point.speedBytesPerSec),
                    series: .value("Direction", point.direction),
                    stacking: .unstacked
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [lineColor.opacity(0.22), lineColor.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.monotone)
                LineMark(
                    x: .value("Time", point.time),
                    y: .value("Speed", point.speedBytesPerSec),
                    series: .value("Direction", point.direction)
                )
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(lineColor)
                .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: -(maxSpeed * 0.03)...(maxSpeed * 1.15))
            .frame(height: 64)
            .clipped()
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
                Text(NSLocalizedString("network.upload", value: "Отправка", comment: ""))
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Spacer()
                Text(formatSpeed(uploadSpeed))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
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
    private func formatSpeed(_ bytesPerSec: Double) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        formatter.countStyle = .decimal
        formatter.includesUnit = true
        formatter.isAdaptive = true
        let perSec = NSLocalizedString("network.per_sec", value: "/с", comment: "")
        return formatter.string(fromByteCount: Int64(bytesPerSec)) + perSec
    }
}

private struct WiFiPasswordRow: View {
    let ssid: String
    let labelWidth: CGFloat
    @State private var password: String?
    @State private var isRevealed = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Text(NSLocalizedString("network.wifi_password", value: "Пароль Wi-Fi:", comment: ""))
                .font(.system(size: 11))
                .foregroundColor(.primary.opacity(0.5))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: labelWidth, alignment: .leading)

            HStack(spacing: 6) {
                if isRevealed, let password {
                    Text(password)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.primary.opacity(0.85))
                        .textSelection(.enabled)

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(password, forType: .string)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundColor(copied ? .green : .secondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(String(repeating: "•", count: 11))
                        .font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.85))
                }

                Button {
                    if isRevealed {
                        isRevealed = false
                    } else if password != nil {
                        isRevealed = true
                    } else {
                        Task {
                            let pw = await Task.detached(priority: .userInitiated) {
                                NetworkDiagnosticsService.fetchWiFiPassword(ssid: ssid)
                            }.value
                            if let pw {
                                password = pw
                                isRevealed = true
                            }
                        }
                    }
                } label: {
                    Image(systemName: isRevealed ? "eye" : "eye.slash")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
    }
}

struct NetworkDiagnosticsCardView: View {
    @ObservedObject var diag: NetworkDiagnosticsService

    private var pingColor: Color {
        guard let ms = diag.internetPingMs else { return .red }
        if ms < 30 { return .green }
        if ms < 85 { return .orange }
        return .red
    }

    private var maxPing: Double {
        max(diag.pingHistory.map { $0.ms }.max() ?? 50, 20)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(pingColor)
                Text(NSLocalizedString("network.diagnostics_title", value: "Диагностика и DNS", comment: ""))
                    .font(.system(size: 14, weight: .bold))

                Spacer()

                if let ms = diag.internetPingMs {
                    Text(String(format: "%.1f ms", ms))
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundColor(pingColor)
                } else {
                    Text(NSLocalizedString("network.no_response", value: "Нет ответа", comment: ""))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.red)
                }
            }

            HStack {
                Text("\(NSLocalizedString("network.router_short", value: "Роутер", comment: "")) (\(diag.routerIP)): \(diag.routerPingMs.map { String(format: "%.1f ms", $0) } ?? "—")")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Jitter: \(String(format: "%.1f ms", diag.jitterMs)) · \(NSLocalizedString("network.loss", value: "Потери", comment: "")): \(String(format: "%.0f%%", diag.packetLossPercent))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }

            if diag.pingHistory.count >= 2 {
                Chart(diag.pingHistory) { point in
                    AreaMark(x: .value("Time", point.time), y: .value("Ping", point.ms))
                        .foregroundStyle(LinearGradient(colors: [pingColor.opacity(0.24), pingColor.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", point.time), y: .value("Ping", point.ms))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(pingColor)
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...(maxPing * 1.15))
                .frame(height: 52)
                .clipped()
            }

            Divider().opacity(0.3)

            HStack(spacing: 8) {
                Text(NSLocalizedString("network.quick_dns", value: "Быстрый DNS", comment: ""))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                if !diag.activeServiceName.isEmpty {
                    Text("(\(diag.activeServiceName))")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if let msg = diag.statusMessage {
                    Text(msg)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.green)
                }

                Menu {
                    ForEach(DNSPreset.allCases) { preset in
                        Button { diag.applyDNS(preset) } label: {
                            HStack {
                                Text(preset.title)
                                if diag.activeDNSPreset == preset { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if diag.isApplyingDNS { ProgressView().controlSize(.mini) }
                        Text(diag.activeDNSPreset.title)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(diag.activeServiceName.isEmpty || diag.isApplyingDNS)

                Button { diag.flushDNSCache() } label: {
                    Label(NSLocalizedString("network.flush_dns", value: "Сбросить DNS-кэш", comment: ""), systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
                .disabled(diag.isApplyingDNS)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(NSColor.controlBackgroundColor).opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }
}
