import AppKit

enum BarSection: Int {
    case hidden, visible, unlocated
}

// AX and WindowServer both use global points measured from the top of the primary display.
struct MenuBarLayout {
    struct Slot {
        let frame: CGRect
        let onScreen: Bool
    }

    let band: CGRect
    let notch: Range<CGFloat>?
    let otherBands: [CGRect]
    let slots: [Slot]

    @MainActor static func snapshot(on screen: NSScreen) -> MenuBarLayout {
        func barBand(_ screen: NSScreen) -> CGRect {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! NSNumber
            let bounds = CGDisplayBounds(number.uint32Value)
            return CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width,
                          height: max(NSStatusBar.system.thickness, screen.safeAreaInsets.top))
        }
        let band = barBand(screen)
        let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let slots: [Slot] = windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == NSWindow.Level.statusBar.rawValue,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 0, abs(frame.minY - band.minY) < 3,
                  abs(frame.height - band.height) < 5 else { return nil }
            return Slot(frame: frame, onScreen: window[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
        var notch: Range<CGFloat>?
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           left.maxX < right.minX {
            let offset = band.minX - screen.frame.minX
            notch = (left.maxX + offset)..<(right.minX + offset)
        }
        return MenuBarLayout(band: band, notch: notch,
                             otherBands: NSScreen.screens.filter { $0 != screen }.map(barBand), slots: slots)
    }

    func section(for frame: CGRect?) -> BarSection {
        guard let frame, !frame.isEmpty, !frame.isInfinite,
              frame.midX.isFinite, frame.midY.isFinite else { return .unlocated }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard !otherBands.contains(where: { $0.contains(center) }),
              center.y >= band.minY - 1, center.y < band.maxY + 1 else { return .unlocated }
        if center.x < band.minX || center.x >= band.maxX || notch?.contains(center.x) == true { return .hidden }

        // AX can report the inner button while WindowServer reports the padded status window.
        // A window from another Space may share a frame with the currently visible instance.
        let matching = slots.filter {
            abs($0.frame.midX - center.x) <= 2 && $0.frame.width >= frame.width - 3
        }
        if matching.contains(where: \.onScreen) { return .visible }
        if !matching.isEmpty { return .hidden }
        return .unlocated
    }

    func arranged(_ entries: [MenuExtra]) -> [MenuExtra] {
        entries.map { item in
            var item = item
            item.section = section(for: item.frame)
            return item
        }.sorted { lhs, rhs in
            if lhs.section != rhs.section { return lhs.section.rawValue < rhs.section.rawValue }
            guard lhs.section != .unlocated, let left = lhs.frame, let right = rhs.frame else { return false }
            return left.minX < right.minX
        }
    }
}
