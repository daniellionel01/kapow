import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let overlay = OverlayController()
    private let settings = SettingsWindow()
    private let welcome = WelcomeWindow()
    private var permissionItem: NSMenuItem?
    private let menu = NSMenu()
    private var toggleItem: NSMenuItem?
    private var clearItem: NSMenuItem?
    private var soundItem: NSMenuItem?
    private var toolbarItem: NSMenuItem?
    private var petItem: NSMenuItem?
    private var feedItem: NSMenuItem?
    private var bubblesItem: NSMenuItem?
    private let pet = Pet()
    private let bubbles = BubbleWrap()
    private var minesItem: NSMenuItem?
    private let mines = Minesweeper()
    private var typewriterItem: NSMenuItem?
    private let typewriter = Typewriter()
    private var hotKeys: [ShortcutKind: UInt32] = [:]
    private lazy var automation = Automation(overlay: overlay) { [weak self] in
        self?.openSettings()
    }
    private var launched = false
    private var resumeAfterSettings = false
    private var pendingURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        guard launched else {
            pendingURLs += urls
            return
        }
        urls.forEach(automation.handle)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = editingMenu()
        HandAsset.preloadThumbnails(PointerStyle.allCases.compactMap(\.assetName))
        Log.write("launch \(Bundle.main.bundlePath) trusted=\(AXIsProcessTrusted())")
        CursorHider.enableBackgroundHiding()
        overlay.onActiveChanged = { [weak self] in
            self?.updateIcon()
            self?.automation.writeState()
        }
        overlay.onSoundChanged = { [weak self] in
            self?.refreshMenu()
            self?.automation.writeState()
        }
        overlay.extraPassThrough = { [weak self] in
            guard let self = self else {
                return []
            }
            let icon = self.statusItem.isVisible ? self.statusItem.button?.window?.frame : nil
            return [icon, self.bubbles.frame, self.mines.frame, self.pet.frame].compactMap { $0 }
        }
        setupStatusItem()
        setupSettings()
        setupPet()
        setupBubbles()
        setupTypewriter()
        registerHotKeys()

        overlay.onNeedsPermission = { [weak self] in
            self?.welcome.show()
        }
        welcome.onTryIt = { [weak self] in
            self?.overlay.activate()
        }
        if !UserDefaults.standard.bool(forKey: WelcomeWindow.shownKey) || !AXIsProcessTrusted() {
            welcome.show()
        } else if Preferences.turnOnAtLaunch {
            overlay.activate()
        }

        automation.writeState()
        launched = true
        pendingURLs.forEach(automation.handle)
        pendingURLs = []
    }

    // Opening Kapow while it is running shows Settings, which is the way back when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlay.deactivate()
        try? FileManager.default.removeItem(at: Automation.stateURL)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateIcon()
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let permission = NSMenuItem(title: "Allow Accessibility…", action: #selector(showWelcome), keyEquivalent: "")
        permissionItem = permission
        menu.addItem(permission)
        let toggle = NSMenuItem(title: "", action: #selector(toggle), keyEquivalent: "")
        let clear = NSMenuItem(title: "", action: #selector(clearInk), keyEquivalent: "")
        let sound = NSMenuItem(title: "Tap Sound", action: #selector(toggleSound), keyEquivalent: "")
        let toolbar = NSMenuItem(title: "Show Toolbar", action: #selector(toggleToolbar), keyEquivalent: "")
        toggleItem = toggle
        clearItem = clear
        soundItem = sound
        toolbarItem = toolbar
        menu.addItem(toggle)
        menu.addItem(clear)
        menu.addItem(sound)
        menu.addItem(toolbar)
        menu.addItem(.separator())
        let pet = NSMenuItem(title: "", action: #selector(togglePet), keyEquivalent: "")
        petItem = pet
        menu.addItem(pet)
        let feed = NSMenuItem(title: "", action: #selector(feedPet), keyEquivalent: "")
        feedItem = feed
        menu.addItem(feed)
        let bubbles = NSMenuItem(title: "", action: #selector(toggleBubbles), keyEquivalent: "")
        bubblesItem = bubbles
        menu.addItem(bubbles)
        let mines = NSMenuItem(title: "", action: #selector(toggleMines), keyEquivalent: "")
        minesItem = mines
        menu.addItem(mines)
        let typewriter = NSMenuItem(title: "", action: #selector(toggleTypewriter), keyEquivalent: "")
        typewriterItem = typewriter
        menu.addItem(typewriter)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Kapow", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        menu.delegate = self

        statusItem.isVisible = Preferences.showMenuBarIcon
        NotificationCenter.default.addObserver(forName: Preferences.changed, object: nil, queue: .main) { [weak self] _ in
            guard let item = self?.statusItem, item.isVisible != Preferences.showMenuBarIcon else {
                return
            }
            item.isVisible = Preferences.showMenuBarIcon
        }
        observeMenuBarChanges()
    }

    // The status button keeps the layout of the menu bar it was drawn on. Moving to a display with a different
    // menu bar height or scale (a notched laptop to an external screen) clips the symbol until the image is set
    // again, so set it again whenever the button's screen or the display setup changes.
    private func observeMenuBarChanges() {
        let center = NotificationCenter.default
        let refresh: (Notification) -> Void = { [weak self] note in
            guard let self = self else {
                return
            }
            if let window = note.object as? NSWindow, window !== self.statusItem.button?.window {
                return
            }
            DispatchQueue.main.async { self.updateIcon() }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: refresh)
        center.addObserver(forName: NSWindow.didChangeScreenNotification, object: nil, queue: .main, using: refresh)
        center.addObserver(forName: NSWindow.didChangeBackingPropertiesNotification, object: nil, queue: .main, using: refresh)
    }

    private func setupPet() {
        pet.play = { [weak self] in self?.overlay.play($0) }
        overlay.onHit = { [weak self] p, level in self?.pet.click(at: p, level: level) }
        pet.game = { [weak self] in
            guard let frame = self?.mines.frame, let id = self?.mines.windowNumber else {
                return nil
            }
            return (frame, id)
        }
        pet.handsOff = { [weak self] in self?.bubbles.isOpen ?? false }
        pet.setOut(Preferences.deskPet)
        NotificationCenter.default.addObserver(forName: Preferences.changed, object: nil, queue: .main) { [weak self] _ in
            self?.pet.setOut(Preferences.deskPet)
            self?.pet.applySettings()
        }
    }

    private func setupBubbles() {
        bubbles.play = { [weak self] in self?.overlay.play($0) }
        let changed: () -> Void = { [weak self] in
            self?.overlay.games = [self?.bubbles.frame, self?.mines.frame].compactMap { $0 }
        }
        bubbles.onChanged = changed
        mines.onChanged = changed
        // The board can be moved, so where it is gets looked up each time.
        overlay.isGame = { [weak self] p in
            [self?.bubbles.frame, self?.mines.frame].contains { $0?.contains(p) == true }
        }
        overlay.stopPlaying = { [weak self] in
            self?.bubbles.isOpen == true ? self?.bubbles.close() : self?.mines.close()
        }
        mines.play = { [weak self] in self?.overlay.play($0) }
        mines.onWin = { [weak self] in self?.pet.celebrate() }
        mines.onBoom = { [weak self] in self?.pet.click(at: $0, level: 5) }
        automation.onMines = { [weak self] in self?.toggleMines() }
        automation.onFeed = { [weak self] in self?.feedPet() }
        automation.onHome = { [weak self] in self?.pet.visitHome() }
        automation.onBubbles = { [weak self] in self?.toggleBubbles() }
        automation.onDone = { [weak self] word in
            self?.bubbles.close()
            self?.pet.celebrate()
            self?.overlay.play(.boom)
            Announcement.show(word)
        }
    }

    /// Calls her first if she isn't out.
    @objc private func feedPet() {
        if !Preferences.deskPet {
            Preferences.deskPet = true
        }
        pet.feed()
    }

    @objc private func toggleMines() {
        bubbles.close()
        mines.toggle()
    }

    @objc private func toggleBubbles() {
        mines.close()
        bubbles.toggle()
    }

    private func setupTypewriter() {
        typewriter.play = { [weak self] in self?.overlay.play($0) }
        typewriter.setOn(Preferences.typewriter)
        NotificationCenter.default.addObserver(forName: Preferences.changed, object: nil, queue: .main) { [weak self] _ in
            self?.typewriter.setOn(Preferences.typewriter)
        }
        automation.onTypewriter = { value in
            switch value {
            case "on": Preferences.typewriter = true
            case "off": Preferences.typewriter = false
            default: Preferences.typewriter.toggle()
            }
        }
    }

    @objc private func toggleTypewriter() {
        Preferences.typewriter.toggle()
    }

    @objc private func togglePet() {
        Preferences.deskPet.toggle()
    }

    private func setupSettings() {
        settings.model.registerShortcut = { [weak self] s, kind in
            self?.apply(s, for: kind) ?? false
        }
        settings.onClose = { [weak self] in
            guard let self = self, self.resumeAfterSettings else {
                return
            }
            self.resumeAfterSettings = false
            self.overlay.activate()
        }
        settings.model.onRecording = { [weak self] recording in
            if recording {
                self?.unregisterHotKeys()
            } else {
                self?.registerHotKeys()
            }
        }
    }

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        guard wantsMenu else {
            overlay.toggle()
            return
        }
        refreshMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        overlay.suspendInput(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        overlay.suspendInput(false)
    }

    private func refreshMenu() {
        let on = overlay.isActive
        toggleItem?.title = "\(on ? "Turn Pointer Off" : "Turn Pointer On")    \(Preferences.toggleShortcut.display)"
        clearItem?.title = "Clear Drawing    \(Preferences.clearShortcut.display)"
        soundItem?.state = overlay.soundOn ? .on : .off
        toolbarItem?.state = overlay.toolbarShown ? .on : .off
        petItem?.title = "Desk Pet    \(Preferences.petShortcut.display)"
        petItem?.state = Preferences.deskPet ? .on : .off
        feedItem?.title = "Feed Her a Fly    \(Preferences.feedShortcut.display)"
        feedItem?.isHidden = !Preferences.deskPet
        bubblesItem?.title = "Bubble Wrap    \(Preferences.bubblesShortcut.display)"
        bubblesItem?.state = bubbles.isOpen ? .on : .off
        minesItem?.title = "Minesweeper    \(Preferences.minesShortcut.display)"
        minesItem?.state = mines.isOpen ? .on : .off
        typewriterItem?.title = "Typewriter    \(Preferences.typewriterShortcut.display)"
        typewriterItem?.state = Preferences.typewriter ? .on : .off
        permissionItem?.isHidden = AXIsProcessTrusted()
    }

    /// Saves a shortcut and registers it, or puts the old one back if the new keys can't be registered.
    private func apply(_ s: Shortcut, for kind: ShortcutKind) -> Bool {
        let old = Preferences.shortcut(kind)
        unregisterHotKeys()
        Preferences.setShortcut(s, kind)
        registerHotKeys()
        if hotKeys[kind] != nil {
            return true
        }
        unregisterHotKeys()
        Preferences.setShortcut(old, kind)
        registerHotKeys()
        return false
    }

    /// Registers each shortcut that isn't registered yet. One that another app holds stays unregistered
    /// without keeping the others from working.
    private func registerHotKeys() {
        for kind in ShortcutKind.allCases where hotKeys[kind] == nil {
            let s = Preferences.shortcut(kind)
            hotKeys[kind] = HotKeyCenter.shared.register(keyCode: s.keyCode, modifiers: s.modifiers) { [weak self] in
                self?.hotKeyPressed(kind)
            }
        }
    }

    private func hotKeyPressed(_ kind: ShortcutKind) {
        switch kind {
        case .toggle: overlay.toggle()
        case .clear: overlay.clearInk()
        case .loupe: overlay.toggleLoupe()
        case .whiteboard:
            overlay.activate()
            overlay.toggleWhiteboard()
        case .toolbar: overlay.toggleToolbar()
        case .pet: togglePet()
        case .bubbles: toggleBubbles()
        case .mines: toggleMines()
        case .feed: feedPet()
        case .typewriter: toggleTypewriter()
        }
    }

    private func unregisterHotKeys() {
        hotKeys.values.forEach(HotKeyCenter.shared.unregister)
        hotKeys = [:]
    }

    @objc private func toggle() {
        overlay.toggle()
    }

    @objc private func clearInk() {
        overlay.clearInk()
    }

    @objc private func toggleSound() {
        overlay.soundOn.toggle()
    }

    @objc private func toggleToolbar() {
        overlay.setToolbarShown(!overlay.toolbarShown, saved: true)
    }

    @objc func openSettings() {
        // In pointer mode the hand is the everyday cursor, so it comes back when Settings closes.
        resumeAfterSettings = resumeAfterSettings || (overlay.isActive && Preferences.pointerMode)
        overlay.exit()
        settings.show()
    }

    @objc private func showWelcome() {
        overlay.exit()
        welcome.show()
    }

    @objc private func quit() {
        overlay.deactivate()
        NSApp.terminate(nil)
    }

    private func updateIcon() {
        let on = overlay.isActive
        let image = NSImage(systemSymbolName: on ? "hand.point.up.left.fill" : "hand.point.up.left",
                            accessibilityDescription: "Kapow")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        image?.isTemplate = true
        statusItem.button?.image = image
        if overlay.isLatched, let image = image {
            statusItem.button?.image = AppDelegate.tinted(image, .systemOrange)
            statusItem.button?.toolTip = overlay.isClickThrough
                ? "Kapow clicks go through — double-tap ⇧ to tap again, click to turn off"
                : "Kapow taps — double-tap ⇧ for normal clicks, click to turn off"
            return
        }
        statusItem.button?.toolTip = overlay.isActive
            ? "Kapow is on — click to turn off, right-click for the menu"
            : "Kapow — click to turn on, right-click for the menu"
    }

    // Status bar buttons ignore contentTintColor on template images, so bake the colour in.
    private static func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        return tinted
    }

    private func editingMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit Kapow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }
}
