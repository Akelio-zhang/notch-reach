import AppKit
import ApplicationServices
import os

struct MenuCommand: Sendable {
    let title: String
    let enabled: Bool
    let marked: Bool
    let target: MenuTarget
    let children: [MenuCommand]
}

struct MenuExtra: Identifiable, Sendable {
    let id: String
    let pinKey: String
    let title: String
    let detail: String
    let owner: String
    let icon: NSImage?
    let target: MenuTarget
    var frame: CGRect?
    var section: BarSection = .unlocated

    var displayName: String {
        if detail.isEmpty || detail == title { return title }
        return "\(title) · \(detail)"
    }

    static func matching(_ entries: [MenuExtra], query: String) -> [MenuExtra] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter {
            term.isEmpty || [$0.title, $0.detail, $0.owner].contains { $0.localizedStandardContains(term) }
        }
    }
}

struct MenuTarget: Sendable {
    // Copies share the lock, including when an action changes this handle's timeout.
    private let element: OSAllocatedUnfairLock<AXUIElement>

    init(_ element: AXUIElement) {
        self.element = OSAllocatedUnfairLock(uncheckedState: element)
    }

    // When the target publishes an NSMenu, the commands can be presented at the
    // pocket itself. The original status item's offscreen anchor is immaterial.
    func commands() -> [MenuCommand] {
        @Sendable func readMenu(on parent: AXUIElement) -> [MenuCommand] {
            guard let children = parent.attribute(kAXChildrenAttribute) as? [AXUIElement],
                  let menu = children.first(where: { $0.attribute(kAXRoleAttribute) as? String == kAXMenuRole }),
                  let items = menu.attribute(kAXChildrenAttribute) as? [AXUIElement] else { return [] }
            let keys = [kAXTitleAttribute, kAXEnabledAttribute, kAXMenuItemMarkCharAttribute, kAXRoleAttribute]
            return items.compactMap { item in
                var values: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(item, keys as CFArray, [], &values) == .success,
                      let fields = values as? [Any], fields.count == keys.count,
                      fields[3] as? String == kAXMenuItemRole else { return nil }
                return MenuCommand(title: fields[0] as? String ?? "", enabled: fields[1] as? Bool ?? true,
                                   marked: !(fields[2] as? String ?? "").isEmpty, target: MenuTarget(item),
                                   children: readMenu(on: item))
            }
        }
        return element.withLock { readMenu(on: $0) }
    }

    func open() -> AXError {
        element.withLock { element in
            // A tracking menu can keep the AX request outstanding until the menu closes.
            AXUIElementSetMessagingTimeout(element, 1.5)
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            if result == .actionUnsupported {
                return AXUIElementPerformAction(element, kAXShowMenuAction as CFString)
            }
            return result
        }
    }

    func press() -> AXError {
        element.withLock { AXUIElementPerformAction($0, kAXPressAction as CFString) }
    }
}

extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }
}

enum MenuExtras {
    static func scan(_ app: NSRunningApplication) -> [MenuExtra] {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        guard let value = root.attribute(kAXExtrasMenuBarAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        let bar = value as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, 0.35)
        guard let children = bar.attribute(kAXChildrenAttribute) as? [AXUIElement],
              !children.isEmpty else { return [] }

        let owner = app.localizedName ?? app.bundleIdentifier ?? String(app.processIdentifier)
        let bundle = app.bundleIdentifier ?? app.executableURL?.path ?? owner
        let isSystemBar = ["com.apple.controlcenter", "com.apple.systemuiserver"].contains(bundle.lowercased())
        let icon = app.icon
        let keys = [kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute,
                    kAXPositionAttribute, kAXSizeAttribute]
        var occurrences: [String: Int] = [:]

        // Deliberately keep items with offscreen or zero-sized frames.
        return children.enumerated().compactMap { index, element in
            AXUIElementSetMessagingTimeout(element, 0.35)
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &raw) == .success,
                  let values = raw as? [Any], values.count == keys.count else { return nil }
            let labels = values.prefix(4).map {
                ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            let identifier = labels[0]
            let label = labels.dropFirst().first { !$0.isEmpty && $0 != owner }
            let key = identifier.isEmpty ? "slot-\(index)" : identifier
            let occurrence = occurrences[key, default: 0]
            occurrences[key] = occurrence + 1
            let pinKey = "\(bundle)/\(key)/\(occurrence)"
            let fallback = children.count > 1 ? "图标 \(index + 1)" : ""
            let title = isSystemBar ? label ?? identifier.components(separatedBy: ".").last : owner
            let name = title.flatMap { $0.isEmpty ? nil : $0 } ?? owner
            var titleForDisplay = name
            var detail = isSystemBar && name != owner ? owner : label ?? fallback
            var image = icon
            if isSystemBar, let key = identifier.lowercased().split(separator: ".").last {
                let symbols = ["wifi": ("Wi-Fi", "wifi"), "bluetooth": ("蓝牙", "bolt.horizontal"),
                               "battery": ("电池", "battery.75percent"), "clock": ("时钟", "clock"),
                               "sound": ("声音", "speaker.wave.2"), "focusmode": ("专注模式", "moon"),
                               "controlcenter": ("控制中心", "switch.2"), "display": ("显示器", "display"),
                               "nowplaying": ("正在播放", "play.circle"), "spotlight": ("聚焦", "magnifyingglass")]
                if let (shortName, symbol) = symbols[String(key)] {
                    titleForDisplay = shortName
                    detail = label ?? owner
                    image = NSImage(systemSymbolName: symbol, accessibilityDescription: shortName) ?? icon
                }
            }
            var origin = CGPoint.zero
            var size = CGSize.zero
            var frame: CGRect?
            let point = values[4] as CFTypeRef, extent = values[5] as CFTypeRef
            if CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
               AXValueGetValue(point as! AXValue, .cgPoint, &origin),
               AXValueGetValue(extent as! AXValue, .cgSize, &size) {
                frame = CGRect(origin: origin, size: size)
            }
            return MenuExtra(id: "\(app.processIdentifier)/\(pinKey)", pinKey: pinKey,
                             title: titleForDisplay, detail: detail, owner: owner, icon: image,
                             target: MenuTarget(element), frame: frame)
        }
    }
}
