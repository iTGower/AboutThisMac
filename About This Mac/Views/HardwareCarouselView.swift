//
//  HardwareCarouselView.swift
//  About This Mac
//
//  Created by iTGemini on 08.12.2026.
//

import AppKit
import SwiftUI

struct HardwareCarouselView<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @Binding var currentIndex: Int
    
    var cardWidth: CGFloat? = 295
    var horizontalSpacing: CGFloat = 16
    var chevronSize: CGFloat = 16
    var alwaysShowChevrons: Bool = true
    var transition: AnyTransition = .asymmetric(
        insertion: .move(edge: .trailing).combined(with: .opacity),
        removal: .move(edge: .leading).combined(with: .opacity)
    )
    
    @ViewBuilder let content: (Item) -> Content
    
    @State private var scrollMonitor: Any?
    @State private var lastSwipeTime: Date = .distantPast
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: horizontalSpacing) {
                if alwaysShowChevrons || items.count > 1 {
                    chevronButton("chevron.left", enabled: currentIndex > 0, action: previousItem)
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
                    chevronButton("chevron.right", enabled: currentIndex < items.count - 1, action: nextItem)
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
            setupTrackpadSwipe()
        }
        .onDisappear {
            removeTrackpadSwipe()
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
    
    private func chevronButton(_ systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: chevronSize, weight: .bold))
                .foregroundColor(enabled ? Color.primary : Color.secondary.opacity(0.2))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
    
    private func previousItem() {
        guard currentIndex > 0 else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentIndex -= 1
        }
    }
    
    private func nextItem() {
        guard currentIndex < items.count - 1 else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            currentIndex += 1
        }
    }
    
    // MARK: - Trackpad Two-Finger Swipe
    
    private func setupTrackpadSwipe() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard items.count > 1 else { return event }
            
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
