//
//  AccessibilityDump.swift
//  WhatsTheMove
//
//  Debug builds only: `-wtmAXDump YES` prints what VoiceOver can reach on the
//  screen a few seconds after launch (`-wtmAXDumpDelay <seconds>`, default 6),
//  one element per line: traits, label, value, hint and custom actions. Use it
//  with DebugLaunch's arguments to reach a screen, and read it with
//    xcrun simctl launch --console-pty booted com.ayo.WhatsTheMove ... -wtmAXDump YES
//  then keep the lines that start with [AX]. With a sheet open, only the sheet
//  is printed. The order is the accessibility tree's, close to VoiceOver's
//  swipe order but not always the same (section headers can come last). It checks
//  labels, not a VoiceOver run: gestures, focus and announcements aren't
//  covered.
//
//  The simulator only builds the accessibility tree for an assistive client,
//  so this turns on UI automation the way UI test frameworks do (KIF,
//  EarlGrey), through libAccessibility's private switch. Compiled out of
//  release builds.
//

import UIKit

#if DEBUG
enum AccessibilityDump {
    static func startIfRequested() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "wtmAXDump"),
              let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let setter = dlsym(library, "_AXSSetAutomationEnabled"),
              let getter = dlsym(library, "_AXSAutomationEnabled") else { return }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        typealias IsEnabled = @convention(c) () -> Int32
        let setEnabled = unsafeBitCast(setter, to: SetEnabled.self)
        // The switch is the simulator's, not the app's: put it back after.
        let before = unsafeBitCast(getter, to: IsEnabled.self)()
        setEnabled(1)
        let delay = defaults.double(forKey: "wtmAXDumpDelay")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay > 0 ? delay : 6))
            var seen = Set<ObjectIdentifier>()
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows where !window.isHidden {
                    // VoiceOver reads only the topmost sheet, not what's under it.
                    var top = window.rootViewController
                    while let presented = top?.presentedViewController { top = presented }
                    walk(top?.view ?? window, &seen)
                }
            }
            print("[AX] end")
            setEnabled(before)
        }
    }

    // MARK: - Walking the tree

    @MainActor private static func walk(_ object: NSObject, _ seen: inout Set<ObjectIdentifier>) {
        guard seen.insert(ObjectIdentifier(object)).inserted, !object.accessibilityElementsHidden else { return }
        if let view = object as? UIView, view.isHidden || view.alpha == 0 { return }
        if object.isAccessibilityElement {
            print(line(for: object))
            return // VoiceOver reads an element whole, not what's inside it.
        }
        if let elements = object.accessibilityElements as? [NSObject] {
            for element in elements { walk(element, &seen) }
            return
        }
        let count = object.accessibilityElementCount()
        if count > 0, count != NSNotFound {
            for index in 0..<count {
                if let element = object.accessibilityElement(at: index) as? NSObject { walk(element, &seen) }
            }
        } else if let view = object as? UIView {
            for subview in view.subviews { walk(subview, &seen) }
        }
    }

    private static func line(for element: NSObject) -> String {
        var parts = ["[AX]", traitNames(element.accessibilityTraits), "\"\(element.accessibilityLabel ?? "")\""]
        if let value = element.accessibilityValue, !value.isEmpty { parts.append("value \"\(value)\"") }
        if let hint = element.accessibilityHint, !hint.isEmpty { parts.append("hint \"\(hint)\"") }
        // What Voice Control answers to, when set apart from the label.
        if let names = element.accessibilityUserInputLabels, !names.isEmpty, names != [element.accessibilityLabel ?? ""] {
            parts.append("say [\(names.joined(separator: ", "))]")
        }
        if let actions = element.accessibilityCustomActions, !actions.isEmpty {
            parts.append("actions [\(actions.map(\.name).joined(separator: ", "))]")
        }
        return parts.joined(separator: " ")
    }

    private static func traitNames(_ traits: UIAccessibilityTraits) -> String {
        let names: [(UIAccessibilityTraits, String)] = [
            (.button, "button"), (.link, "link"), (.header, "header"), (.selected, "selected"),
            (.image, "image"), (.adjustable, "adjustable"), (.staticText, "text"),
            (.notEnabled, "dimmed"), (.searchField, "search"), (.tabBar, "tabbar"), (.updatesFrequently, "live"),
        ]
        let found = names.filter { traits.contains($0.0) }.map(\.1)
        return found.isEmpty ? "element" : found.joined(separator: ",")
    }
}
#endif
