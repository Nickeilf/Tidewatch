import AppKit
import Combine
import SwiftUI

/// The popover's appearance setting.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    static let key = "appearance"

    var label: String {
        switch self {
        case .system: return L.t("Match System")
        case .light: return L.t("Light")
        case .dark: return L.t("Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// How the menu bar icon is drawn.
enum MenuBarStyle: String, CaseIterable, Identifiable {
    /// One bar per agent in its logo's colour, an amber dot when something waits.
    case colour
    /// A template image that macOS tints like every other menu bar icon.
    case monochrome
    var id: String { rawValue }
    static let key = "menuBarStyle"

    var label: String {
        switch self {
        case .colour: return L.t("Colour")
        case .monochrome: return L.t("Monochrome")
        }
    }
}

/// Tracks whether the menu bar itself is light or dark. That follows the wallpaper behind it, not the system
/// appearance, so it is read from the status item's own button and watched for changes.
final class MenuBarAppearance: ObservableObject {
    static let shared = MenuBarAppearance()
    @Published private(set) var isDark = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

    private var observation: NSKeyValueObservation?
    private var attempts = 0

    /// Finds the status item button once MenuBarExtra has created it, then follows its appearance.
    func start() {
        guard observation == nil else { return }
        guard let button = Self.statusButton() else {
            attempts += 1
            if attempts < 20 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.start() } }
            return
        }
        observation = button.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] view, _ in
            let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            DispatchQueue.main.async {
                guard let self, self.isDark != dark else { return }
                self.isDark = dark
                log.notice("Menu bar appearance: \(dark ? "dark" : "light", privacy: .public)")
            }
        }
    }

    private static func statusButton() -> NSView? {
        for window in NSApp.windows where window.className.contains("StatusBar") {
            if let button = find(in: window.contentView) { return button }
        }
        return nil
    }

    private static func find(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view is NSStatusBarButton { return view }
        for sub in view.subviews { if let found = find(in: sub) { return found } }
        return nil
    }
}
