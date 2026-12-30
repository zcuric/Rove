import AppKit

// Build menus on demand. Tool discovery and the active folder can change
// at any time, including while another browser has focus.
extension Workspace {
    func toolbarCommand(_ action: Action) -> NSMenuItem {
        let item = BlockItem(label(action), symbol: action.symbol) { [weak self] in self?.perform(action) }
        let shortcut = action.shortcut
        item.keyEquivalent = shortcut.0
        item.keyEquivalentModifierMask = shortcut.1
        item.isEnabled = enabled(action)
        return item
    }

    func fillSplitMenu(_ menu: NSMenu) {
        menu.autoenablesItems = false
        func group(_ actions: [Action]) {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            for action in actions { menu.addItem(toolbarCommand(action)) }
        }
        if enabled(.openSide) { group([.openSide, .openBelow]) }
        group([.split, .stack, .paneCommands])
        if page.right != nil {
            group([.zoomPane, .swap, .switchPane, .compare])
            if page.splitOrigin == nil || page.zoomed { group([.separateTabs]) }
            if !page.zoomed { group([.copyAcross, .moveAcross]) }
        }
        group([.verticalTabs, .duplicateTab, .reopen, .newWindow])
    }

    func fillTerminalMenu(_ menu: NSMenu) {
        if catalog.terminals.isEmpty { catalog.refreshTerminals() }
        let order: [Action] =
            preferences.externalByDefault
            ? [.terminal, .console, .newConsole] : [.console, .newConsole, .terminal]
        for action in order { menu.addItem(toolbarCommand(action)) }
        menu.addItem(.separator())
        menu.addItem(BlockItem("Inspect Folder with AI…", symbol: Action.ai.symbol) { [weak self] in self?.inspect() })
        for tool in catalog.agents {
            menu.addItem(BlockItem(tool.name + "…") { [weak self] in self?.inspect(tool) })
        }
        menu.addItem(.separator())
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu(title: title)
            item.submenu = child
            menu.addItem(item)
            return child
        }
        let external = submenu("Open Folder Externally")
        let preference = submenu("Default External Terminal")
        func choice(_ name: String, _ id: String) {
            let item = BlockItem(name) { [weak self] in self?.catalog.preference = id }
            item.state = catalog.preference == id ? .on : .off
            preference.addItem(item)
        }
        choice("Automatic", "")
        for app in catalog.available {
            external.addItem(
                BlockItem(app.name) { [weak self] in
                    guard let self else { return }
                    self.openTerminal(at: self.pane.root, using: app)
                })
            choice(app.name, app.id)
        }
        menu.addItem(.separator())
        menu.addItem(BlockItem("Add CLI…") { [weak self] in self?.catalog.addTool(self?.window) })
        if !catalog.custom.isEmpty {
            let remove = submenu("Remove CLI")
            for path in catalog.custom {
                remove.addItem(
                    BlockItem(URL(fileURLWithPath: path).lastPathComponent) { [weak self] in
                        self?.catalog.remove(path)
                    })
            }
        }
        menu.addItem(BlockItem("Rescan for Tools") { [weak self] in self?.catalog.refresh() })
    }
}
