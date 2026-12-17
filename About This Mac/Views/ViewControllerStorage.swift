import AppKit
import SwiftUI

enum StorageCarouselEntry: Identifiable {
    case drive(DriveItem)
    case optical(Int, OpticalDriveItem)
    case thunderbolt(Int, ThunderboltBusItem)
    
    var id: String {
        switch self {
        case .drive(let d): return "drive-\(d.id)"
        case .optical(let idx, let o): return "opt-\(idx)-\(o.id)"
        case .thunderbolt(let idx, let t): return "tb-\(idx)-\(t.id)"
        }
    }
}

struct StorageView: View {
    @StateObject private var driveManager = HCDriveManager.shared
    @State private var isAnimated = false
    @State private var currentDriveIndex: Int = 0
    @State private var detailsCache: [String: StorageHardwareDetails] = [:]
    @State private var opticalDrives: [OpticalDriveItem] = []
    @State private var thunderboltBuses: [ThunderboltBusItem] = []
    
    private var entries: [StorageCarouselEntry] {
        driveManager.drives.map { .drive($0) }
        + opticalDrives.enumerated().map { .optical($0.offset, $0.element) }
        + thunderboltBuses.filter { !$0.connectedDevices.isEmpty }.enumerated().map { .thunderbolt($0.offset, $0.element) }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            if entries.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                HardwareCarouselView(items: entries, currentIndex: $currentDriveIndex, cardWidth: 295) { entry in
                    switch entry {
                    case .drive(let drive):
                        StorageDriveCardView(drive: drive, isAnimated: isAnimated, cachedDetails: $detailsCache[drive.mountPoint])
                    case .optical(let idx, let drive):
                        OpticalDriveCardView(entryID: "opt-\(idx)-\(drive.id)", drive: drive, isAnimated: isAnimated) {
                            StorageHardwareInspector.invalidateBusCache(); reloadPeripherals()
                        }
                    case .thunderbolt(let idx, let bus):
                        ThunderboltBusCardView(entryID: "tb-\(idx)-\(bus.id)", bus: bus, isAnimated: isAnimated)
                    }
                }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            detailsCache.removeAll(); driveManager.reloadDrives(); reloadPeripherals()
            withAnimation(.easeOut(duration: 0.2)) { isAnimated = true }
        }
        .onChange(of: driveManager.drives) { _, newDrives in
            let active = Set(newDrives.map(\.mountPoint))
            detailsCache = detailsCache.filter { active.contains($0.key) }
        }
    }
    
    private func reloadPeripherals() {
        Task {
            let res = await Task.detached(priority: .utility) { StorageHardwareInspector.collectOpticalAndThunderbolt() }.value
            opticalDrives = res.optical; thunderboltBuses = res.tb
        }
    }
}

private struct OpticalDriveCardView: View {
    let entryID: String; let drive: OpticalDriveItem; let isAnimated: Bool; let onRefresh: () -> Void
    @State private var showPopover = false; @State private var isHovering = false; @State private var isEjecting = false
    
    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let nsImg = NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/CDAudioVolumeIcon.icns") {
                    Image(nsImage: nsImg).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "opticaldiscdrive").resizable().aspectRatio(contentMode: .fit).foregroundColor(.primary)
                }
            }
            .frame(width: 80, height: 80)
            .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
            .padding(.top, 4)
            VStack(spacing: 4) {
                Text("\(drive.name) (\(drive.interconnect))").font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Text(drive.mediaInserted ?? NSLocalizedString("storage.no_disc", value: "Нет диска", comment: "")).font(.system(size: 12, weight: .medium)).foregroundColor(.primary.opacity(0.55)).lineLimit(1)
                Text(drive.writeCapabilities ?? drive.readCapabilities ?? "CD / DVD").font(.system(size: 12)).foregroundColor(.primary.opacity(0.85)).lineLimit(1)
            }
            Text("OPTICAL").font(.system(size: 10, weight: .bold)).foregroundColor(.primary.opacity(0.55)).padding(.horizontal, 6).padding(.vertical, 2)
            VStack(spacing: 6) {
                ProgressView(value: drive.mediaInserted != nil ? 1.0 : 0.0, total: 1.0).progressViewStyle(.linear).tint(.orange).frame(width: 245)
                Text(drive.mediaInserted != nil ? "CD / DVD" : NSLocalizedString("storage.no_disc", value: "Нет диска", comment: "")).font(.system(size: 14))
            }.padding(.bottom, 4)
        }
        .padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.black.opacity(isHovering ? 0.14 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(isHovering ? 0.15 : 0.05), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button {
                guard !isEjecting else { return }; isEjecting = true
                Task { await StorageHardwareInspector.ejectOpticalTray(); onRefresh(); isEjecting = false }
            } label: {
                Image(systemName: "eject.fill").font(.system(size: 12, weight: .bold)).foregroundColor(.primary.opacity(0.75))
                    .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.08)))
            }.buttonStyle(.plain).padding(10).disabled(isEjecting)
        }
        .scaleEffect(isHovering ? 1.01 : 1.0).opacity(isAnimated ? 1 : 0).onHover { isHovering = $0 }.pointerStyle(.link)
        .onTapGesture { showPopover.toggle() }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Image(systemName: "opticaldiscdrive.fill"); Text(drive.name).font(.system(size: 13, weight: .bold)) }
                Divider()
                Text("\(NSLocalizedString("storage.key.protocol", value: "Protocol", comment: "")): \(drive.interconnect)").font(.system(size: 12))
                if let fw = drive.firmware { Text("\(NSLocalizedString("storage.key.firmware", value: "Firmware", comment: "")): \(fw)").font(.system(size: 12)) }
                if let r = drive.readCapabilities { Text("\(NSLocalizedString("storage.read_support", value: "Read", comment: "")): \(r)").font(.system(size: 12)) }
                if let w = drive.writeCapabilities { Text("\(NSLocalizedString("storage.write_support", value: "Write", comment: "")): \(w)").font(.system(size: 12)) }
            }.padding(16).frame(minWidth: 300, maxWidth: 400)
        }
        .help(NSLocalizedString("storage.card_tooltip", value: "Нажмите или ⌥↵ для подробностей", comment: "Storage card details tooltip"))
        .onReceive(NotificationCenter.default.publisher(for: .toggleCarouselItemPopover), perform: handlePopoverToggle)
        .onReceive(NotificationCenter.default.publisher(for: .closeCarouselItemPopover), perform: handlePopoverClose)
    }
    
    private func handlePopoverToggle(_ notification: Notification) {
        if let targetID = notification.object as? String, targetID == entryID {
            showPopover.toggle()
        }
    }
    
    private func handlePopoverClose(_ notification: Notification) {
        if showPopover { showPopover = false }
    }
}

private struct ThunderboltBusCardView: View {
    let entryID: String; let bus: ThunderboltBusItem; let isAnimated: Bool
    @State private var showPopover = false; @State private var isHovering = false
    private var hasDevices: Bool { !bus.connectedDevices.isEmpty }
    
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.horizontal")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .font(.system(size: 56, weight: .light))
                .foregroundColor(.primary.opacity(0.88))
                .frame(width: 72, height: 72)
                .padding(.top, 8)
            VStack(spacing: 4) {
                Text(bus.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Text(bus.speed ?? "Thunderbolt / USB4").font(.system(size: 12, weight: .medium)).foregroundColor(.primary.opacity(0.55)).lineLimit(1)
                Text(hasDevices ? (bus.connectedDevices.first?.name ?? "") : NSLocalizedString("storage.no_tb_devices", value: "Устройства не подключены", comment: ""))
                    .font(.system(size: 12)).foregroundColor(.primary.opacity(0.85)).lineLimit(1)
            }
            Text("THUNDERBOLT").font(.system(size: 10, weight: .bold)).foregroundColor(.primary.opacity(0.55)).padding(.horizontal, 6).padding(.vertical, 2)
            VStack(spacing: 6) {
                ProgressView(value: hasDevices ? 1.0 : 0.25, total: 1.0).progressViewStyle(.linear).tint(.cyan).frame(width: 245)
                Text(bus.speed ?? "40 Gb/s").font(.system(size: 14))
            }.padding(.bottom, 4)
        }
        .padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .background(RoundedRectangle(cornerRadius: 15).fill(Color.black.opacity(isHovering ? 0.14 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(isHovering ? 0.15 : 0.05), lineWidth: 1))
        .scaleEffect(isHovering ? 1.01 : 1.0).opacity(isAnimated ? 1 : 0).onHover { isHovering = $0 }.pointerStyle(.link)
        .onTapGesture { showPopover.toggle() }
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Image(systemName: "bolt.horizontal.fill").foregroundColor(.cyan); Text(bus.name).font(.system(size: 13, weight: .bold)) }
                Divider()
                if let speed = bus.speed { Text("\(NSLocalizedString("storage.key.bus_speed", value: "Bus Speed", comment: "")): \(speed)").font(.system(size: 12)) }
                if let fw = bus.firmwareVersion { Text("\(NSLocalizedString("storage.key.firmware", value: "Firmware", comment: "")): \(fw)").font(.system(size: 12)) }
                if bus.connectedDevices.isEmpty {
                    Text(NSLocalizedString("storage.no_tb_devices", value: "Устройства не подключены", comment: "")).font(.system(size: 12)).foregroundColor(.secondary)
                } else {
                    Divider()
                    ForEach(bus.connectedDevices) { dev in
                        Text("• \(dev.name)").font(.system(size: 12, weight: .medium))
                    }
                }
            }.padding(16).frame(minWidth: 300, maxWidth: 400)
        }
        .help(NSLocalizedString("storage.card_tooltip", value: "Нажмите или ⌥↵ для подробностей", comment: "Storage card details tooltip"))
        .onReceive(NotificationCenter.default.publisher(for: .toggleCarouselItemPopover), perform: handlePopoverToggle)
        .onReceive(NotificationCenter.default.publisher(for: .closeCarouselItemPopover), perform: handlePopoverClose)
    }
    
    private func handlePopoverToggle(_ notification: Notification) {
        if let targetID = notification.object as? String, targetID == entryID {
            showPopover.toggle()
        }
    }
    
    private func handlePopoverClose(_ notification: Notification) {
        if showPopover { showPopover = false }
    }
}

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
