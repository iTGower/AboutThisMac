//
//  ViewControllerStorage.swift
//  About This Mac
//
//  Created by iTGemini on 08.11.2026.
//

import AppKit
import SwiftUI

// MARK: - Main Storage View

struct StorageView: View {
    
    @StateObject private var driveManager = HCDriveManager.shared
    @State private var isAnimated = false
    @State private var currentDriveIndex: Int = 0
    @State private var detailsCache: [String: StorageHardwareDetails] = [:]
    
    var body: some View {
        VStack(spacing: 0) {
            if driveManager.drives.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                
                HardwareCarouselView(
                    items: driveManager.drives,
                    currentIndex: $currentDriveIndex,
                    cardWidth: 295
                ) { drive in
                    StorageDriveCardView(
                        drive: drive,
                        isAnimated: isAnimated,
                        cachedDetails: $detailsCache[drive.mountPoint]
                    )
                }
                
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            detailsCache.removeAll()
            driveManager.reloadDrives()
            withAnimation(.easeOut(duration: 0.2)) {
                isAnimated = true
            }
        }
        .onChange(of: driveManager.drives) { _, newDrives in
            let activeMountPoints = Set(newDrives.map(\.mountPoint))
            detailsCache = detailsCache.filter { activeMountPoints.contains($0.key) }
        }
    }
}

// MARK: - Classic AppKit Hosting Controller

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
