import AppKit
import MarkusCore

extension AppDelegate: NSMenuDelegate {
    private static let recentMenu = "Open Recent"
    private static let themeMenu = "Theme"

    @objc func showAbout() {
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor, .paragraphStyle: center,
        ]
        let credits = NSMutableAttributedString(string: "Made by Josh Gummersall\n", attributes: style)
        let link = style.merging([.link: URL(string: "https://standardlabs.dev")!]) { $1 }
        credits.append(NSAttributedString(string: "standardlabs.dev", attributes: link))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            menu.items = items
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            bar.addItem(item)
            if title == "Window" { NSApp.windowsMenu = menu }
        }

        let hideOthers = item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option])
        add("Markus", [
            item("About Markus", #selector(showAbout)), .separator(),
            item("Settings…", #selector(openSettings), ","), .separator(),
            item("Hide Markus", #selector(NSApplication.hide), "h"), hideOthers,
            item("Show All", #selector(NSApplication.unhideAllApplications)), .separator(),
            item("Quit Markus", #selector(NSApplication.terminate), "q"),
        ])
        add("File", [
            item("New Tab", #selector(newTab), "t"),
            item("New Window", #selector(newWindow), "n"),
            item("Open…", #selector(showRecentFiles), "o"),
            item("Browse…", #selector(openDocument), "o", [.command, .shift]), submenu(Self.recentMenu), .separator(),
            item("Save a Copy…", #selector(saveCopy), "s"),
            item("Print…", #selector(printPage)),
            item("Open in Editor", #selector(openInEditor), "e"),
            item("Show in Finder", #selector(showInFinder)),
            item("Copy Path", #selector(copyPath)), .separator(),
            item("Close Tab", #selector(NSWindow.performClose), "w"),
            item("Reopen Closed Tab", #selector(reopenClosedTab), "t", [.command, .shift]),
        ])
        add("Edit", [
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"), .separator(),
            item("Find…", #selector(showFind), "f"),
            item("Find Next", #selector(findNext), "g"),
            item("Find Previous", #selector(findPrevious), "g", [.command, .shift]),
        ])
        let appearance = submenu("Appearance")
        appearance.submenu!.items = zip(Appearance.allCases, ["Match System", "Light", "Dark"]).map { value, title in
            let choice = item(title, #selector(chooseAppearance))
            choice.representedObject = value.rawValue
            return choice
        }
        add("View", [
            submenu(Self.themeMenu), appearance,
            item("Choose Theme…", #selector(showThemes), "c", [.command, .shift]),
            shortcut(#selector(nextAppearance), "a", [.command, .shift]), .separator(),
            item("Zoom In", #selector(zoomIn), "+"),
            item("Zoom Out", #selector(zoomOut), "-"),
            item("Actual Size", #selector(zoomReset), "0"), .separator(),
            item("Outline", #selector(toggleOutline), "b"),
            item("Back", #selector(goBack), "["),
            item("Forward", #selector(goForward), "]"), .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.command, .control]),
        ])
        let tabs = (1...9).map { number in
            let choice = shortcut(#selector(selectTab), "\(number)")
            choice.tag = number
            return choice
        }
        // "=" is the unshifted "+" key on most keyboards.
        let zoomInUnshifted = shortcut(#selector(zoomIn), "=")
        add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize), "m"),
            item("Zoom", #selector(NSWindow.performZoom)), .separator(),
            item("Show Previous Tab", #selector(showPreviousTab), "{", [.command, .shift]),
            item("Show Next Tab", #selector(showNextTab), "}", [.command, .shift]),
            item("Go to Open File…", #selector(showOpenFiles), "p"), .separator(),
        ] + tabs + [zoomInUnshifted])
        add("Help", [item("Keyboard Shortcuts", #selector(showKeys), "?", [.command, .shift])])
        return bar
    }

    private func item(
        _ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    /// An item that is not shown. Only its keys work.
    private func shortcut(
        _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = item("", action, key, modifiers)
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    /// A submenu that `menuNeedsUpdate` can fill each time it opens.
    private func submenu(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = NSMenu(title: title)
        item.submenu!.delegate = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        switch menu.title {
        case Self.recentMenu:
            let recent = NSDocumentController.shared.recentDocumentURLs.prefix(10)
            menu.items = recent.map { url in
                let choice = item(url.lastPathComponent, #selector(openRecent))
                choice.representedObject = url
                choice.toolTip = url.path
                return choice
            }
            menu.addItem(.separator())
            let clear = item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments))
            clear.target = NSDocumentController.shared
            menu.addItem(clear)
        case Self.themeMenu:
            menu.items = settings.themeNames.map { name in
                let choice = item(Theme.title(name), #selector(chooseTheme))
                choice.representedObject = name
                choice.state = name == settings.config.theme ? .on : .off
                return choice
            }
        default:
            break
        }
    }
}
