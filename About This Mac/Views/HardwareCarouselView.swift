//
//  HardwareCarouselView.swift
//  About This Mac
//
//  Created by iTGemini on 08.12.2026.
//

import AppKit
import SwiftUI

extension Notification.Name {
    static let toggleCarouselItemPopover = Notification.Name("toggleCarouselItemPopover")
    static let toggleActiveCarouselPopover = Notification.Name("toggleActiveCarouselPopover")
    static let closeCarouselItemPopover = Notification.Name("closeCarouselItemPopover")
    static let carouselPreviousItem = Notification.Name("carouselPreviousItem")
    static let carouselNextItem = Notification.Name("carouselNextItem")
}

struct HardwareCarouselView<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @Binding var currentIndex: Int
    
    var cardWidth: CGFloat? = 295
    var horizontalSpacing: CGFloat = 16
    var chevronSize: CGFloat = 16
    var alwaysShowChevrons: Bool = true
    var wrapAround: Bool = true
    var transition: AnyTransition = .asymmetric(
        insertion: .move(edge: .trailing).combined(with: .opacity),
        removal: .move(edge: .leading).combined(with: .opacity)
    )
    var onSelect: ((Item) -> Void)? = nil
    
    @ViewBuilder let content: (Item) -> Content
    
    private final class MonitorBox {
        var onScroll: ((NSEvent) -> Void)?
        var onKeyDown: ((NSEvent) -> Bool)?
    }
    
    @State private var monitorBox = MonitorBox()
    @State private var eventMonitor: Any?
    @State private var lastSwipeTime: Date = .distantPast
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: horizontalSpacing) {
                if alwaysShowChevrons || items.count > 1 {
                    chevronButton(
                        "chevron.left",
                        enabled: wrapAround ? items.count > 1 : currentIndex > 0,
                        tooltip: NSLocalizedString("carousel.previous.tooltip", value: "Предыдущий (⌥←)", comment: "Previous item tooltip"),
                        action: previousItem
                    )
                }
                
                ZStack {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index == currentIndex {
                            content(item)
                                .transition(transition)
                        }
                    }
                }
                .frame(width: cardWidth)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 20, coordinateSpace: .local)
                        .onEnded { value in
                            guard items.count > 1 else { return }
                            if value.translation.width < -30 {
                                nextItem()
                            } else if value.translation.width > 30 {
                                previousItem()
                            }
                        }
                )
                
                if alwaysShowChevrons || items.count > 1 {
                    chevronButton(
                        "chevron.right",
                        enabled: wrapAround ? items.count > 1 : currentIndex < items.count - 1,
                        tooltip: NSLocalizedString("carousel.next.tooltip", value: "Следующий (⌥→)", comment: "Next item tooltip"),
                        action: nextItem
                    )
                }
            }
            .padding(.horizontal, 8)
            
            if items.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<items.count, id: \.self) { index in
                        Circle()
                            .fill(index == currentIndex ? Color.primary.opacity(0.7) : Color.primary.opacity(0.2))
                            .frame(width: 5, height: 5)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                NotificationCenter.default.post(name: .closeCarouselItemPopover, object: nil)
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    currentIndex = index
                                }
                            }
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
        }
        .onAppear {
            monitorBox.onScroll = handleScrollWheel
            monitorBox.onKeyDown = handleKeyDown
            setupEventMonitors()
        }
        .onChange(of: items.count) { _, _ in
            monitorBox.onScroll = handleScrollWheel
            monitorBox.onKeyDown = handleKeyDown
        }
        .onDisappear {
            removeEventMonitors()
        }
        .onReceive(NotificationCenter.default.publisher(for: .carouselPreviousItem)) { _ in
            previousItem()
        }
        .onReceive(NotificationCenter.default.publisher(for: .carouselNextItem)) { _ in
            nextItem()
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleActiveCarouselPopover)) { _ in
            triggerCurrentItemSelection()
        }
        .onChange(of: items.count) { _, newCount in
            if currentIndex >= newCount {
                withAnimation(.easeInOut(duration: 0.25)) {
                    currentIndex = max(0, newCount - 1)
                }
            }
        }
    }
    
    // MARK: - Navigation
    
    private func chevronButton(_ systemName: String, enabled: Bool, tooltip: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: chevronSize, weight: .bold))
                .foregroundColor(enabled ? Color.primary : Color.secondary.opacity(0.2))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(tooltip)
    }
    
    private func previousItem() {
        guard items.count > 1 else { return }
        NotificationCenter.default.post(name: .closeCarouselItemPopover, object: nil)
        if currentIndex > 0 {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentIndex -= 1
            }
        } else if wrapAround {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentIndex = items.count - 1
            }
        }
    }
    
    private func nextItem() {
        guard items.count > 1 else { return }
        NotificationCenter.default.post(name: .closeCarouselItemPopover, object: nil)
        if currentIndex < items.count - 1 {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentIndex += 1
            }
        } else if wrapAround {
            withAnimation(.easeInOut(duration: 0.25)) {
                currentIndex = 0
            }
        }
    }
    
    private func triggerCurrentItemSelection() {
        guard items.indices.contains(currentIndex) else { return }
        let selectedItem = items[currentIndex]
        if let onSelect {
            onSelect(selectedItem)
        } else {
            NotificationCenter.default.post(
                name: .toggleCarouselItemPopover,
                object: AnyHashable(selectedItem.id)
            )
        }
    }
    
    // MARK: - Trackpad & Keyboard Events
    
    private func setupEventMonitors() {
        monitorBox.onScroll = handleScrollWheel
        monitorBox.onKeyDown = handleKeyDown
        guard eventMonitor == nil else { return }
        let box = monitorBox
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { event in
            switch event.type {
            case .scrollWheel:
                box.onScroll?(event)
                return event
            case .keyDown:
                return (box.onKeyDown?(event) ?? false) ? nil : event
            default:
                return event
            }
        }
    }
    
    private func handleScrollWheel(_ event: NSEvent) {
        guard items.count > 1 else { return }
        
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) && abs(event.scrollingDeltaX) > 15 {
            let now = Date()
            if now.timeIntervalSince(lastSwipeTime) > 0.35 {
                lastSwipeTime = now
                if event.scrollingDeltaX < 0 {
                    nextItem()
                } else {
                    previousItem()
                }
            }
        }
    }
    
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if let firstResponder = NSApp.keyWindow?.firstResponder, firstResponder is NSTextView {
            return false
        }
        
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let relevantModifiers = modifiers.subtracting([.numericPad, .function, .capsLock])
        
        guard relevantModifiers == .option else {
            return false
        }
        
        switch event.keyCode {
        case 123: // Option + Left arrow
            guard items.count > 1 else { return false }
            previousItem()
            return true
        case 124: // Option + Right arrow
            guard items.count > 1 else { return false }
            nextItem()
            return true
        case 36, 76: // Option + Return / Enter
            if items.indices.contains(currentIndex) {
                triggerCurrentItemSelection()
                return true
            }
            return false
        default:
            return false
        }
    }
    
    private func removeEventMonitors() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
