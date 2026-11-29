import AppKit

@main
final class MenuExtrasTests: NSObject {
    private var fixture: NSStatusItem?
    private var pressed = false

    static func main() {
        let target = MenuTarget(AXUIElementCreateApplication(getpid()))
        var items = [
            MenuExtra(id: "2", pinKey: "wifi", title: "Wi-Fi", detail: "家庭网络", owner: "控制中心", icon: nil, target: target),
            MenuExtra(id: "1", pinKey: "cafe", title: "Café", detail: "", owner: "Café", icon: nil, target: target)
        ]
        precondition(MenuExtra.matching(items, query: "   ").map(\.id) == ["2", "1"])
        for term in ["wi-fi", "  家庭  ", "控制中心"] {
            precondition(MenuExtra.matching(items, query: term).map(\.id) == ["2"])
        }
        precondition(MenuExtra.matching(items, query: "cafe").map(\.id) == ["1"])
        precondition(MenuExtra.matching(items, query: "不存在").isEmpty)

        let band = CGRect(x: 0, y: 0, width: 1512, height: 33)
        let visible = CGRect(x: 1300, y: 0, width: 38, height: 33)
        let hidden = visible.offsetBy(dx: -100, dy: 0)
        let layout = MenuBarLayout(band: band, notch: 664..<848,
                                   otherBands: [band.offsetBy(dx: -1512, dy: -100)], slots: [
                                    .init(frame: visible, onScreen: false), .init(frame: visible, onScreen: true),
                                    .init(frame: hidden, onScreen: false)
                                   ])
        precondition(layout.section(for: visible.insetBy(dx: 4, dy: 3)) == .visible)
        precondition(layout.section(for: hidden) == .hidden)
        precondition(layout.section(for: visible.offsetBy(dx: -600, dy: 0)) == .hidden)
        precondition(layout.section(for: visible.offsetBy(dx: -1600, dy: 0)) == .hidden)
        precondition(layout.section(for: visible.offsetBy(dx: -1512, dy: -100)) == .unlocated)
        precondition(layout.section(for: .zero) == .unlocated && layout.section(for: nil) == .unlocated)
        precondition(layout.section(for: visible.offsetBy(dx: 0, dy: 982)) == .unlocated)
        let right = MenuExtra(id: "3", pinKey: "a", title: "A", detail: "", owner: "控制中心",
                              icon: nil, target: target, frame: visible)
        items[0].frame = hidden
        items[1].frame = hidden.offsetBy(dx: -500, dy: 0)
        let ordered = layout.arranged([right] + items)
        precondition(ordered.map(\.id) == ["1", "2", "3"])
        precondition(MenuExtra.matching(ordered, query: "控制中心").map(\.id) == ["2", "3"])
        print("PASS physical left-to-right order, hidden/visible grouping, search, multiple Spaces and displays")

        if CommandLine.arguments.contains("--live") {
            let tester = MenuExtrasTests()
            withExtendedLifetime(tester) { tester.runLive() }
        }
    }

    @objc private func didPress() { pressed = true }

    // Exercise only our own temporary status item and keep the main run loop free to serve AX.
    private func runLive() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        fixture = item
        let marker = "BarPocket Test Item"
        item.button?.title = "T"
        item.button?.setAccessibilityLabel(marker)
        item.button?.target = self
        item.button?.action = #selector(didPress)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
            let items = MenuExtras.scan(.current)
            guard let extra = items.first(where: { $0.detail == "T" || $0.detail == marker }) else {
                fputs("Live check could not read its own status item through Accessibility.\n", stderr)
                exit(2)
            }
            guard let frame = extra.frame else {
                fputs("Could not read the test item's AX frame.\n", stderr)
                exit(2)
            }
            print("PASS read native status-item geometry \(frame)")
            let result = extra.target.open()
            DispatchQueue.main.async {
                if let screen = NSScreen.main {
                    let placement = MenuBarLayout.snapshot(on: screen).section(for: frame)
                    print("Native fixture placement: \(placement)")
                }
                guard self.pressed else {
                    fputs("Live AX result=\(result.rawValue), button received action=\(self.pressed).\n", stderr)
                    exit(3)
                }
                print("PASS discover and activate a native status item through Accessibility")
                NSStatusBar.system.removeStatusItem(item)
                let menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                self.fixture = menuItem
                menuItem.button?.title = "M"
                let menu = NSMenu()
                let nested = NSMenu()
                let parent = menu.addItem(withTitle: "Group", action: nil, keyEquivalent: "")
                parent.submenu = nested
                let command = nested.addItem(withTitle: "Fixture", action: #selector(self.didPress), keyEquivalent: "")
                command.target = self
                command.state = .on
                self.pressed = false
                menuItem.menu = menu
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                    guard let menuExtra = MenuExtras.scan(.current).first(where: { $0.detail == "M" }) else {
                        fputs("Could not discover the menu-backed status item.\n", stderr)
                        exit(4)
                    }
                    let commands = menuExtra.target.commands()
                    guard let command = commands.first(where: { $0.title == "Group" })?.children.first,
                          command.title == "Fixture", command.enabled, command.marked else {
                        fputs("Could not read the native menu's nested command and state.\n", stderr)
                        exit(4)
                    }
                    let menuResult = command.target.press()
                    DispatchQueue.main.async {
                        NSStatusBar.system.removeStatusItem(menuItem)
                        guard self.pressed else {
                            fputs("Native menu command did not run (\(menuResult.rawValue)).\n", stderr)
                            exit(4)
                        }
                        print("PASS discover and perform a checked command inside a native submenu")
                        application.terminate(nil)
                    }
                }
            }
        }
        application.run()
    }
}
