import AppKit
import Carbon.HIToolbox
import SwiftUI

final class PocketPanel: NSPanel {
    var moveSelection: ((Int) -> Void)?
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let editor = firstResponder as? NSTextView, !editor.hasMarkedText() {
            switch Int(event.keyCode) {
            case kVK_LeftArrow where editor.string.isEmpty: moveSelection?(-1); return
            case kVK_RightArrow where editor.string.isEmpty: moveSelection?(1); return
            case kVK_UpArrow: moveSelection?(-1); return
            case kVK_DownArrow: moveSelection?(1); return
            case kVK_Escape: orderOut(nil); return
            default: break
            }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@main
@MainActor
final class BarPocket: NSObject, NSApplicationDelegate {
    private let model = PocketModel()
    private let panel = PocketPanel(contentRect: .zero, styleMask: [.borderless],
                                    backing: .buffered, defer: false)
    private var statusItem: NSStatusItem!
    private var hotKey: EventHotKeyRef?
    private var keyHandler: EventHandlerRef?
    private var accessTimer: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = BarPocket()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "BarPocket"
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "拾栏")
            button.toolTip = "拾栏 · 打开菜单栏图标"
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseDown])
        }

        panel.title = "拾栏"
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.moveSelection = { [weak self] in self?.model.moveSelection(by: $0) }

        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "拾栏")
        appMenu.addItem(withTitle: "退出拾栏", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu

        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated {
                (NSApp.delegate as? BarPocket)?.togglePanel(fromStatusItem: false)
            }
            return noErr
        }, 1, &event, nil, &keyHandler)
        if installed == noErr {
            let id = EventHotKeyID(signature: 0x42504B54, id: 1)
            model.shortcutAvailable = RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey),
                                                          id, GetApplicationEventTarget(), 0, &hotKey) == noErr
        }
        DispatchQueue.main.async { self.showPanel(fromStatusItem: false) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel(fromStatusItem: false)
        return true
    }

    @objc private func statusClicked() { togglePanel(fromStatusItem: true) }

    private func togglePanel(fromStatusItem: Bool) {
        if panel.isVisible { panel.orderOut(nil) }
        else { showPanel(fromStatusItem: fromStatusItem) }
    }

    private func showPanel(fromStatusItem: Bool) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        model.query = ""
        model.selection = nil
        model.opening = nil
        model.refresh(on: screen)
        let visible = screen.visibleFrame
        let width = min(model.trusted ? 920 : 360, visible.width - 16)
        let height = min(model.trusted ? 222 : 336, visible.height - 16)
        var x = visible.maxX - width - 12
        if fromStatusItem, let button = statusItem.button, let window = button.window {
            let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
            if screen.frame.intersects(rect) { x = rect.midX - width / 2 }
        }
        let top = min(visible.maxY, screen.frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness))
        x = min(max(x, visible.minX + 8), visible.maxX - width - 8)
        let frame = NSRect(x: x.rounded(), y: (top - height - 6).rounded(), width: width, height: height)
        let host = NSHostingView(rootView: PocketView(model: model, openItem: { [weak self] in
            self?.openItem($0)
        }, close: { [weak self] in self?.panel.orderOut(nil) }))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: true)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()

        accessTimer?.invalidate()
        if model.trusted {
            model.waitingForAccess = false
        } else {
            accessTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if AXIsProcessTrusted() { self.showPanel(fromStatusItem: false) }
                    else if !self.panel.isVisible && !self.model.waitingForAccess { self.accessTimer?.invalidate() }
                }
            }
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        panel.orderOut(nil)
        model.opening = nil
        // Opening System Settings hides the panel. Keep watching for the requested grant.
        if !model.waitingForAccess { accessTimer?.invalidate() }
    }

    private func openItem(_ item: MenuExtra) {
        guard model.opening == nil else { return }
        model.opening = item.id
        model.notice = nil
        let mouse = NSEvent.mouseLocation
        let anchor = panel.frame.contains(mouse) ? mouse : CGPoint(x: panel.frame.minX + 16, y: panel.frame.maxY - 96)
        DispatchQueue.global(qos: .userInitiated).async { [id = item.id, title = item.title, target = item.target] in
            let commands = target.commands()
            DispatchQueue.main.async {
                guard self.panel.isVisible, self.model.opening == id else { return }
                self.model.opening = nil
                self.panel.orderOut(nil)
                if commands.contains(where: { !$0.title.isEmpty }) {
                    self.menu(for: commands).popUp(positioning: nil, at: anchor, in: nil)
                } else {
                    self.perform(title: title) { target.open() }
                }
            }
        }
    }

    private func menu(for commands: [MenuCommand]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for command in commands {
            if command.title.isEmpty { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: command.title, action: #selector(runCommand(_:)), keyEquivalent: "")
            item.isEnabled = command.enabled
            item.state = command.marked ? .on : .off
            if command.children.isEmpty {
                item.target = self
                item.representedObject = command
            } else {
                item.submenu = self.menu(for: command.children)
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? MenuCommand else { return }
        perform(title: command.title) { [target = command.target] in target.press() }
    }

    private func perform(title: String, action: @escaping @Sendable () -> AXError) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = action()
            DispatchQueue.main.async {
                switch result {
                case .success: break
                case .cannotComplete, .failure:
                    // AppKit status buttons can deliver the click but return AXError.failure.
                    // A tracking menu may also time out. Reopening here would dismiss that menu.
                    self.model.notice = "「\(title)」尚未确认操作。如果没有响应，可再试一次。"
                default:
                    self.model.notice = "无法执行「\(title)」。应用可能已退出，或未提供可用的辅助功能操作。"
                    self.showPanel(fromStatusItem: false)
                }
            }
        }
    }
}
