import AppKit

/// Menu bar delegate with full menu structure.
class MenuBarDelegate: NSObject, NSMenuDelegate {
    weak var target: MenuActions?

    func buildMenu() -> NSMenu {
        let menu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About WkNNview", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Settings...", action: #selector(showSettings), keyEquivalent: ",")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide WkNNview", action: #selector(NSApplication.hide), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications), keyEquivalent: "h", modifierFlags: [.command, .option])
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit WkNNview", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File menu
        let fileMenuItem = NSMenuItem()
        menu.addItem(fileMenuItem)
        let fileMenu = NSMenu()
        fileMenu.addItem(withTitle: "New Window", action: #selector(newWindow), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "New Tab", action: #selector(newTab), keyEquivalent: "t")
        fileMenu.addItem(withTitle: "New Session", action: #selector(newSession), keyEquivalent: "n", modifierFlags: [.command, .shift])
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Open Location...", action: #selector(openLocation), keyEquivalent: "l")
        fileMenu.addItem(withTitle: "Open File...", action: #selector(openFile), keyEquivalent: "o")
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(closeTab), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.close), keyEquivalent: "w", modifierFlags: [.command, .shift])
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Save Page As...", action: #selector(savePage), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Export Session...", action: #selector(exportSession), keyEquivalent: "e", modifierFlags: [.command, .shift])
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(withTitle: "Print...", action: #selector(printPage), keyEquivalent: "p")
        fileMenuItem.submenu = fileMenu
        fileMenuItem.title = "File"

        // Edit menu
        let editMenuItem = NSMenuItem()
        menu.addItem(editMenuItem)
        let editMenu = NSMenu()
        editMenu.addItem(withTitle: "Undo", action: #selector(NSUndoManager.undo), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: #selector(NSUndoManager.redo), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Paste and Match Style", action: #selector(NSText.pasteAsPlainText), keyEquivalent: "v", modifierFlags: [.command, .option, .shift])
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Find", action: nil, keyEquivalent: "")
        let findMenu = NSMenu()
        findMenu.addItem(withTitle: "Find...", action: #selector(performFindPanelAction), keyEquivalent: "f")
        findMenu.addItem(withTitle: "Find Next", action: #selector(performFindPanelAction), keyEquivalent: "g")
        findMenu.addItem(withTitle: "Find Previous", action: #selector(performFindPanelAction), keyEquivalent: "g", modifierFlags: [.command, .shift])
        editMenu.item(at: 8)?.submenu = findMenu
        editMenu.addItem(withTitle: "Spelling and Grammar", action: nil, keyEquivalent: "")
        let spellingMenu = NSMenu()
        spellingMenu.addItem(withTitle: "Show Spelling and Grammar", action: #selector(performTextFinderAction), keyEquivalent: ":")
        spellingMenu.addItem(withTitle: "Check Document Now", action: #selector(performTextFinderAction), keyEquivalent: ";")
        editMenu.item(at: 9)?.submenu = spellingMenu
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Speech", action: nil, keyEquivalent: "")
        let speechMenu = NSMenu()
        speechMenu.addItem(withTitle: "Start Speaking", action: #selector(startSpeaking), keyEquivalent: "")
        speechMenu.addItem(withTitle: "Stop Speaking", action: #selector(stopSpeaking), keyEquivalent: "")
        editMenu.item(at: 10)?.submenu = speechMenu
        editMenuItem.submenu = editMenu
        editMenuItem.title = "Edit"

        // View menu
        let viewMenuItem = NSMenuItem()
        menu.addItem(viewMenuItem)
        let viewMenu = NSMenu()
        viewMenu.addItem(withTitle: "Reload", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "Force Reload", action: #selector(forceReloadPage), keyEquivalent: "r", modifierFlags: [.command, .shift])
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(resetZoom), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(toggleFullScreen), keyEquivalent: "f", modifierFlags: [.command, .control])
        viewMenu.addItem(withTitle: "Enter Reader View", action: #selector(toggleReaderView), keyEquivalent: "r", modifierFlags: [.command, .shift])
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Show Sidebar", action: #selector(toggleSidebar), keyEquivalent: "s", modifierFlags: [.command, .shift])
        viewMenu.addItem(withTitle: "Show Toolbar", action: #selector(toggleToolbar), keyEquivalent: "t", modifierFlags: [.command, .shift])
        viewMenu.addItem(withTitle: "Customize Toolbar...", action: #selector(customizeToolbar), keyEquivalent: "")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Show Developer Tools", action: #selector(showDeveloperTools), keyEquivalent: "i", modifierFlags: [.command, .option])
        viewMenuItem.submenu = viewMenu
        viewMenuItem.title = "View"

        // History menu
        let historyMenuItem = NSMenuItem()
        menu.addItem(historyMenuItem)
        let historyMenu = NSMenu()
        historyMenu.addItem(withTitle: "Back", action: #selector(goBack), keyEquivalent: "[")
        historyMenu.addItem(withTitle: "Forward", action: #selector(goForward), keyEquivalent: "]")
        historyMenu.addItem(NSMenuItem.separator())
        historyMenu.addItem(withTitle: "Show All History", action: #selector(showHistory), keyEquivalent: "y")
        historyMenu.addItem(NSMenuItem.separator())
        historyMenu.addItem(withTitle: "Clear History...", action: #selector(clearHistory), keyEquivalent: "")
        historyMenuItem.submenu = historyMenu
        historyMenuItem.title = "History"

        // Bookmarks menu
        let bookmarksMenuItem = NSMenuItem()
        menu.addItem(bookmarksMenuItem)
        let bookmarksMenu = NSMenu()
        bookmarksMenu.addItem(withTitle: "Show All Bookmarks", action: #selector(showBookmarks), keyEquivalent: "b")
        bookmarksMenu.addItem(NSMenuItem.separator())
        bookmarksMenu.addItem(withTitle: "Add Bookmark...", action: #selector(addBookmark), keyEquivalent: "d")
        bookmarksMenu.addItem(withTitle: "Add to Reading List", action: #selector(addToReadingList), keyEquivalent: "t", modifierFlags: [.command, .shift])
        bookmarksMenu.addItem(NSMenuItem.separator())
        bookmarksMenu.addItem(withTitle: "Show Reading List", action: #selector(showReadingList), keyEquivalent: "l", modifierFlags: [.command, .shift])
        bookmarksMenuItem.submenu = bookmarksMenu
        bookmarksMenuItem.title = "Bookmarks"

        // Window menu
        let windowMenuItem = NSMenuItem()
        menu.addItem(windowMenuItem)
        let windowMenu = NSMenu()
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Show All Windows", action: #selector(NSApplication.arrangeInFront), keyEquivalent: "")
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.orderFrontRegardless), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        windowMenuItem.title = "Window"

        // Help menu
        let helpMenuItem = NSMenuItem()
        menu.addItem(helpMenuItem)
        let helpMenu = NSMenu()
        helpMenu.addItem(withTitle: "WkNNview Help", action: #selector(showHelp), keyEquivalent: "?")
        helpMenu.addItem(withTitle: "Keyboard Shortcuts", action: #selector(showKeyboardShortcuts), keyEquivalent: "")
        helpMenu.addItem(NSMenuItem.separator())
        helpMenu.addItem(withTitle: "Report an Issue...", action: #selector(reportIssue), keyEquivalent: "")
        helpMenu.addItem(withTitle: "Check for Updates...", action: #selector(checkForUpdates), keyEquivalent: "")
        helpMenuItem.submenu = helpMenu
        helpMenuItem.title = "Help"

        return menu
    }

    // MARK: - App Actions

    @objc private func showAbout() {
        target?.showAbout()
    }

    @objc private func showSettings() {
        target?.showSettings()
    }

    // MARK: - File Actions

    @objc private func newWindow() {
        target?.newWindow()
    }

    @objc private func newTab() {
        target?.newTab()
    }

    @objc private func newSession() {
        target?.newSession()
    }

    @objc private func openLocation() {
        target?.openLocation()
    }

    @objc private func openFile() {
        target?.openFile()
    }

    @objc private func closeTab() {
        target?.closeTab()
    }

    @objc private func savePage() {
        target?.savePage()
    }

    @objc private func exportSession() {
        target?.exportSession()
    }

    @objc private func printPage() {
        target?.printPage()
    }

    // MARK: - View Actions

    @objc private func reloadPage() {
        target?.reloadPage()
    }

    @objc private func forceReloadPage() {
        target?.forceReloadPage()
    }

    @objc private func resetZoom() {
        target?.resetZoom()
    }

    @objc private func zoomIn() {
        target?.zoomIn()
    }

    @objc private func zoomOut() {
        target?.zoomOut()
    }

    @objc private func toggleFullScreen() {
        target?.toggleFullScreen()
    }

    @objc private func toggleReaderView() {
        target?.toggleReaderView()
    }

    @objc private func toggleSidebar() {
        target?.toggleSidebar()
    }

    @objc private func toggleToolbar() {
        target?.toggleToolbar()
    }

    @objc private func customizeToolbar() {
        target?.customizeToolbar()
    }

    @objc private func showDeveloperTools() {
        target?.showDeveloperTools()
    }

    // MARK: - History Actions

    @objc private func goBack() {
        target?.goBack()
    }

    @objc private func goForward() {
        target?.goForward()
    }

    @objc private func showHistory() {
        target?.showHistory()
    }

    @objc private func clearHistory() {
        target?.clearHistory()
    }

    // MARK: - Bookmarks Actions

    @objc private func addBookmark() {
        target?.addBookmark()
    }

    @objc private func addToReadingList() {
        target?.addToReadingList()
    }

    @objc private func showBookmarks() {
        target?.showBookmarks()
    }

    @objc private func showReadingList() {
        target?.showReadingList()
    }

    // MARK: - Other Actions

    @objc private func performFindPanelAction() {
        target?.performFindPanelAction()
    }

    @objc private func performTextFinderAction() {
        target?.performTextFinderAction()
    }

    @objc private func startSpeaking() {
        target?.startSpeaking()
    }

    @objc private func stopSpeaking() {
        target?.stopSpeaking()
    }

    @objc private func showHelp() {
        target?.showHelp()
    }

    @objc private func showKeyboardShortcuts() {
        target?.showKeyboardShortcuts()
    }

    @objc private func reportIssue() {
        target?.reportIssue()
    }

    @objc private func checkForUpdates() {
        target?.checkForUpdates()
    }
}

/// Protocol for menu action targets.
protocol MenuActions: AnyObject {
    func showAbout()
    func showSettings()
    func newWindow()
    func newTab()
    func newSession()
    func openLocation()
    func openFile()
    func closeTab()
    func savePage()
    func exportSession()
    func printPage()
    func reloadPage()
    func forceReloadPage()
    func resetZoom()
    func zoomIn()
    func zoomOut()
    func toggleFullScreen()
    func toggleReaderView()
    func toggleSidebar()
    func toggleToolbar()
    func customizeToolbar()
    func showDeveloperTools()
    func goBack()
    func goForward()
    func showHistory()
    func clearHistory()
    func addBookmark()
    func addToReadingList()
    func showBookmarks()
    func showReadingList()
    func performFindPanelAction()
    func performTextFinderAction()
    func startSpeaking()
    func stopSpeaking()
    func showHelp()
    func showKeyboardShortcuts()
    func reportIssue()
    func checkForUpdates()
}
