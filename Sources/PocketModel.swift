import AppKit
import ApplicationServices
import Combine

@MainActor
final class PocketModel: ObservableObject {
    @Published var trusted = AXIsProcessTrusted()
    @Published var waitingForAccess = false
    @Published var loading = false
    @Published var query = ""
    @Published var selection: String?
    @Published var opening: String?
    @Published var entries: [MenuExtra] = []
    @Published var pins = Set(UserDefaults.standard.stringArray(forKey: "pinnedExtras") ?? [])
    @Published var notice: String?
    @Published var shortcutAvailable = false

    private var display: NSScreen?
    private var scanTask: Task<Void, Never>?

    var matches: [MenuExtra] { MenuExtra.matching(entries, query: query) }

    var selectedItem: MenuExtra? {
        let results = matches
        return results.first { $0.id == selection } ?? results.first
    }

    func moveSelection(by offset: Int) {
        let results = matches
        guard !results.isEmpty else { return }
        let current = results.firstIndex { $0.id == selection } ?? 0
        selection = results[min(max(current + offset, 0), results.count - 1)].id
    }

    func refresh(on screen: NSScreen? = nil) {
        scanTask?.cancel()
        if let screen { display = screen }
        trusted = AXIsProcessTrusted()
        guard trusted, let display else {
            loading = false
            entries = []
            return
        }
        let layout = MenuBarLayout.snapshot(on: display)
        loading = true
        let applications = NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
        scanTask = Task.detached(priority: .userInitiated) {
            var found: [MenuExtra] = []
            for app in applications {
                guard !Task.isCancelled else { return }
                found.append(contentsOf: MenuExtras.scan(app))
            }
            let ordered = layout.arranged(found)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.trusted = AXIsProcessTrusted()
                self.entries = self.trusted ? ordered : []
                self.loading = false
            }
        }
    }

    func togglePin(_ item: MenuExtra) {
        if pins.contains(item.pinKey) {
            pins.remove(item.pinKey)
        } else {
            pins.insert(item.pinKey)
        }
        UserDefaults.standard.set(Array(pins).sorted(), forKey: "pinnedExtras")
    }

    func requestAccess() {
        waitingForAccess = true
        let requestedBefore = UserDefaults.standard.bool(forKey: "requestedAccessibility")
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        UserDefaults.standard.set(true, forKey: "requestedAccessibility")
        if requestedBefore, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
