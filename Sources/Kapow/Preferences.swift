import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    static let toggleDefault = Shortcut(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥H")
    static let clearDefault = Shortcut(keyCode: UInt32(kVK_ANSI_X), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥X")
    static let loupeDefault = Shortcut(keyCode: UInt32(kVK_ANSI_Z), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥Z")
    static let whiteboardDefault = Shortcut(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥W")
    static let bubblesDefault = Shortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥B")
    static let minesDefault = Shortcut(keyCode: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥M")
    static let feedDefault = Shortcut(keyCode: UInt32(kVK_ANSI_F), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥F")
    static let petDefault = Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥P")
    static let toolbarDefault = Shortcut(keyCode: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥T")
    static let typewriterDefault = Shortcut(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey), display: "⌃⌥K")
}

/// The global shortcuts, each saved and registered on its own.
enum ShortcutKind: CaseIterable {
    case toggle, clear, loupe, whiteboard, toolbar, pet, bubbles, mines, feed, typewriter

    /// What the shortcut does, to finish "the shortcut to …".
    var job: String {
        switch self {
        case .toggle: return "turn the pointer on or off"
        case .clear: return "clear the drawing"
        case .loupe: return "turn the loupe on or off"
        case .whiteboard: return "open or close the whiteboard"
        case .toolbar: return "hide or show the toolbar"
        case .pet: return "call the desk pet or send it home"
        case .bubbles: return "open or close the bubble wrap"
        case .mines: return "open or close Minesweeper"
        case .feed: return "feed the desk pet a fly"
        case .typewriter: return "turn the typewriter on or off"
        }
    }

    var fallback: Shortcut {
        switch self {
        case .toggle: return .toggleDefault
        case .clear: return .clearDefault
        case .loupe: return .loupeDefault
        case .whiteboard: return .whiteboardDefault
        case .toolbar: return .toolbarDefault
        case .pet: return .petDefault
        case .bubbles: return .bubblesDefault
        case .mines: return .minesDefault
        case .feed: return .feedDefault
        case .typewriter: return .typewriterDefault
        }
    }
}

enum InteractKey: String, CaseIterable {
    case option, command, control, off

    var title: String {
        switch self {
        case .option: return "⌥ Option"
        case .command: return "⌘ Command"
        case .control: return "⌃ Control"
        case .off: return "Off"
        }
    }

    var symbol: String {
        switch self {
        case .option: return "⌥"
        case .command: return "⌘"
        case .control: return "⌃"
        case .off: return ""
        }
    }

    var cgFlags: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .command: return .maskCommand
        case .control: return .maskControl
        case .off: return []
        }
    }
}

enum InkChoice: String, CaseIterable {
    case rainbow, red, orange, yellow, green, blue, purple, white, black

    var title: String {
        switch self {
        case .rainbow: return "Rainbow"
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .white: return "White"
        case .black: return "Black"
        }
    }

    var color: CGColor? {
        switch self {
        case .rainbow: return nil
        case .red: return Ink.red
        case .orange: return Ink.hex(0xFF8A00)
        case .yellow: return Ink.hex(0xFFCC00)
        case .green: return Ink.hex(0x30C25A)
        case .blue: return Ink.hex(0x0A84FF)
        case .purple: return Ink.hex(0x8754F2)
        case .white: return Ink.hex(0xFFFFFF)
        case .black: return Ink.hex(0x1D1D21)
        }
    }

    func resolved(for style: PointerStyle) -> CGColor {
        color ?? style.inkColor
    }
}

/// The text tool's fonts, all built into macOS.
enum TextFont: String, CaseIterable {
    case handwriting, sans, serif

    var title: String {
        switch self {
        case .handwriting: return "Handwriting"
        case .sans: return "Sans serif"
        case .serif: return "Serif"
        }
    }

    func font(size: CGFloat) -> NSFont {
        switch self {
        case .handwriting: return NSFont(name: "Noteworthy-Bold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        case .sans: return .systemFont(ofSize: size, weight: .semibold)
        case .serif: return NSFont(name: "Charter-Bold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        }
    }
}

enum Preferences {
    static let changed = Notification.Name("KapowPreferencesChanged")

    /// The UserDefaults key of every setting. Resetting all settings removes each one.
    enum Key: String, CaseIterable {
        case toggleShortcut = "shortcut.toggle"
        case clearShortcut = "shortcut.clear"
        case loupeShortcut = "shortcut.loupe"
        case whiteboardShortcut = "shortcut.whiteboard"
        case toolbarShortcut = "shortcut.toolbar"
        case petShortcut = "shortcut.pet"
        case bubblesShortcut = "shortcut.bubbles"
        case minesShortcut = "shortcut.mines"
        case feedShortcut = "shortcut.feed"
        case typewriterShortcut = "shortcut.typewriter"
        case pointerSize, showShadow, fadeSeconds, penSize, trailDelay, trailSpeed, swingHeight, tapRing, screenshotFolder
        case handSound = "sound.hands"
        case tapSound, interactKeepsHand, pointerMode, turnOnAtLaunch, doubleShiftClickThrough, interactKey
        case inkChoice, showToolbar, showMenuBarIcon, showInkButton, pointerStyle
        case restFade, restFadeSeconds, handInScreenshots, textFont, shapeTool, whiteboardStyle, showShortcuts
        case hideWhileScrolling
        case loupeMagnification, loupeSize
        case showStick, deskPet, petSize, petEnergy, petHome, petHomeBuilt, petLarder, minesLevel
        case comicEffects, comicStrength, comicWords, universeGlitch, webSwing, swingEffort, typewriter
    }

    /// Registers the defaults that aren't false or empty the first time a setting is read.
    private static let defaults: UserDefaults = {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Key.pointerSize.rawValue: Double(defaultPointerSize),
            Key.showShadow.rawValue: true,
            Key.petHome.rawValue: true,
            Key.fadeSeconds.rawValue: 3.0,
            Key.penSize.rawValue: 1.0,
            Key.trailDelay.rawValue: 0.6,
            Key.trailSpeed.rawValue: 2000.0,
            Key.handSound.rawValue: true,
            Key.doubleShiftClickThrough.rawValue: true,
            Key.showToolbar.rawValue: true,
            Key.showMenuBarIcon.rawValue: true,
            Key.showInkButton.rawValue: true,
            Key.restFade.rawValue: true,
            Key.swingHeight.rawValue: 1.0,
            Key.tapRing.rawValue: true,
            Key.comicEffects.rawValue: true,
            Key.universeGlitch.rawValue: true,
            Key.webSwing.rawValue: true,
            Key.comicStrength.rawValue: 1.0,
            Key.pointerMode.rawValue: true,
            Key.restFadeSeconds.rawValue: 3.0,
            Key.hideWhileScrolling.rawValue: true,
            Key.loupeMagnification.rawValue: 2.0,
            Key.loupeSize.rawValue: 0.16,
        ])
        return defaults
    }()

    static var toggleShortcut: Shortcut {
        get { loadShortcut(.toggleShortcut) ?? .toggleDefault }
        set { saveShortcut(newValue, .toggleShortcut) }
    }

    static var clearShortcut: Shortcut {
        get { loadShortcut(.clearShortcut) ?? .clearDefault }
        set { saveShortcut(newValue, .clearShortcut) }
    }

    static var loupeShortcut: Shortcut {
        get { loadShortcut(.loupeShortcut) ?? .loupeDefault }
        set { saveShortcut(newValue, .loupeShortcut) }
    }

    static var whiteboardShortcut: Shortcut {
        get { loadShortcut(.whiteboardShortcut) ?? .whiteboardDefault }
        set { saveShortcut(newValue, .whiteboardShortcut) }
    }

    static var toolbarShortcut: Shortcut {
        get { loadShortcut(.toolbarShortcut) ?? .toolbarDefault }
        set { saveShortcut(newValue, .toolbarShortcut) }
    }

    static var petShortcut: Shortcut {
        get { loadShortcut(.petShortcut) ?? .petDefault }
        set { saveShortcut(newValue, .petShortcut) }
    }

    static var bubblesShortcut: Shortcut {
        get { loadShortcut(.bubblesShortcut) ?? .bubblesDefault }
        set { saveShortcut(newValue, .bubblesShortcut) }
    }

    static var typewriterShortcut: Shortcut {
        get { loadShortcut(.typewriterShortcut) ?? .typewriterDefault }
        set { saveShortcut(newValue, .typewriterShortcut) }
    }

    /// A typewriter carriage under the line you're typing on, in any app. It works with the pointer off too.
    static var typewriter: Bool {
        get { bool(.typewriter) }
        set { set(newValue, .typewriter) }
    }

    /// The little spider that lives on the screen. It works with the pointer off too.
    static var deskPet: Bool {
        get { bool(.deskPet) }
        set { set(newValue, .deskPet) }
    }

    static var petHome: Bool {
        get { bool(.petHome) }
        set { set(newValue, .petHome) }
    }

    /// How far she's got with her home, from 0 to 1, and how many flies are put by there. Not settings, so
    /// nobody's told when they change.
    static var petHomeBuilt: Double {
        get { defaults.double(forKey: Key.petHomeBuilt.rawValue) }
        set { defaults.set(newValue, forKey: Key.petHomeBuilt.rawValue) }
    }

    static var petLarder: Int {
        get { defaults.integer(forKey: Key.petLarder.rawValue) }
        set { defaults.set(newValue, forKey: Key.petLarder.rawValue) }
    }

    static var minesShortcut: Shortcut {
        get { loadShortcut(.minesShortcut) ?? .minesDefault }
        set { saveShortcut(newValue, .minesShortcut) }
    }

    static var feedShortcut: Shortcut {
        get { loadShortcut(.feedShortcut) ?? .feedDefault }
        set { saveShortcut(newValue, .feedShortcut) }
    }

    static var minesLevel: MinesLevel {
        get { defaults.string(forKey: Key.minesLevel.rawValue).flatMap(MinesLevel.init(rawValue:)) ?? .easy }
        set { set(newValue.rawValue, .minesLevel) }
    }

    /// The quickest win in seconds, if there was one.
    static func minesBest(_ level: MinesLevel) -> Int? {
        defaults.object(forKey: "minesBest." + level.rawValue) as? Int
    }

    static func setMinesBest(_ seconds: Int, _ level: MinesLevel) {
        defaults.set(seconds, forKey: "minesBest." + level.rawValue)
    }

    static var petSize: PetSize {
        get { defaults.string(forKey: Key.petSize.rawValue).flatMap(PetSize.init(rawValue:)) ?? .medium }
        set { set(newValue.rawValue, .petSize) }
    }

    static var petEnergy: PetEnergy {
        get { defaults.string(forKey: Key.petEnergy.rawValue).flatMap(PetEnergy.init(rawValue:)) ?? .playful }
        set { set(newValue.rawValue, .petEnergy) }
    }

    static func shortcut(_ kind: ShortcutKind) -> Shortcut {
        switch kind {
        case .toggle: return toggleShortcut
        case .clear: return clearShortcut
        case .loupe: return loupeShortcut
        case .whiteboard: return whiteboardShortcut
        case .toolbar: return toolbarShortcut
        case .pet: return petShortcut
        case .bubbles: return bubblesShortcut
        case .mines: return minesShortcut
        case .feed: return feedShortcut
        case .typewriter: return typewriterShortcut
        }
    }

    static func setShortcut(_ s: Shortcut, _ kind: ShortcutKind) {
        switch kind {
        case .toggle: toggleShortcut = s
        case .clear: clearShortcut = s
        case .loupe: loupeShortcut = s
        case .whiteboard: whiteboardShortcut = s
        case .toolbar: toolbarShortcut = s
        case .pet: petShortcut = s
        case .bubbles: bubblesShortcut = s
        case .mines: minesShortcut = s
        case .feed: feedShortcut = s
        case .typewriter: typewriterShortcut = s
        }
    }

    /// How many times the loupe magnifies, within `Loupe.magnificationRange`.
    static let loupeSizeRange: ClosedRange<Double> = 0.08...0.25
    /// The loupe's radius as a fraction of the screen height.
    static var loupeSize: Double {
        get { double(.loupeSize) }
        set { set(newValue, .loupeSize) }
    }

    static var loupeMagnification: Double {
        get { double(.loupeMagnification) }
        set { set(newValue, .loupeMagnification) }
    }

    static let pointerSizeRange: ClosedRange<CGFloat> = 0.08...0.20
    /// The hand's length as a fraction of the screen height.
    static let defaultPointerSize: CGFloat = 0.13

    static var pointerSize: CGFloat {
        get { CGFloat(double(.pointerSize)) }
        set { set(Double(newValue), .pointerSize) }
    }

    /// Comic bursts, words and webs on clicks, in place of the plain ring.
    static var comicEffects: Bool {
        get { bool(.comicEffects) }
        set { set(newValue, .comicEffects) }
    }

    /// Flicking the mouse fast shoots a web to the top of the screen and the hand swings along.
    static var webSwing: Bool {
        get { bool(.webSwing) }
        set { set(newValue, .webSwing) }
    }

    static var swingEffort: SwingEffort {
        get { defaults.string(forKey: Key.swingEffort.rawValue).flatMap(SwingEffort.init(rawValue:)) ?? .normal }
        set { set(newValue.rawValue, .swingEffort) }
    }

    /// Now and then, one of the biggest hits turns the hand into another one for a moment.
    static var universeGlitch: Bool {
        get { bool(.universeGlitch) }
        set { set(newValue, .universeGlitch) }
    }

    /// The words for big hits as typed in Settings, separated by commas. Empty means the built-in ones.
    static var comicWords: String {
        get { defaults.string(forKey: Key.comicWords.rawValue) ?? "" }
        set { set(newValue, .comicWords) }
    }

    /// `comicWords` ready to draw: capitals, at most 16 letters each.
    static var comicWordList: [String] {
        comicWords.split(separator: ",")
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().prefix(16)) }
            .filter { !$0.isEmpty }
    }

    static let comicStrengthRange: ClosedRange<Double> = 0.6...1.8
    /// The size of the comic effects, as a multiple of the default.
    static var comicStrength: Double {
        get { double(.comicStrength) }
        set { set(newValue, .comicStrength) }
    }

    /// The hand on its stick from the bottom of the screen. Off, the hand floats at the pointer like a cursor.
    static var showStick: Bool {
        get { bool(.showStick) }
        set { set(newValue, .showStick) }
    }

    static var showShadow: Bool {
        get { bool(.showShadow) }
        set { set(newValue, .showShadow) }
    }

    static var fadeSeconds: Double {
        get { double(.fadeSeconds) }
        set { set(newValue, .fadeSeconds) }
    }

    /// Line width as a multiple of the default.
    static var penSize: Double {
        get { double(.penSize) }
        set { set(newValue, .penSize) }
    }

    /// The `fadeSeconds` value that makes lines trail the pen instead of fading as a whole.
    static let trailFade: Double = -1

    enum Fade: Equatable {
        case after(Double), keep, trail
    }

    /// How finished lines go, from `fadeSeconds`: 0 keeps them, `trailFade` trails the pen,
    /// anything else fades them after that many seconds.
    static var fade: Fade {
        let seconds = fadeSeconds
        return seconds == 0 ? .keep : seconds < 0 ? .trail : .after(seconds)
    }

    static let trailDelayRange: ClosedRange<Double> = 0.2...2

    /// Seconds from releasing a line until the trail starts erasing it.
    static var trailDelay: Double {
        get { double(.trailDelay) }
        set { set(newValue, .trailDelay) }
    }

    /// How fast the trail erases, in points per second.
    static var trailSpeed: Double {
        get { double(.trailSpeed) }
        set { set(newValue, .trailSpeed) }
    }

    static var handSound: Bool {
        get { bool(.handSound) }
        set { set(newValue, .handSound) }
    }

    static var tapSound: TapSoundChoice {
        get { defaults.string(forKey: Key.tapSound.rawValue).flatMap(TapSoundChoice.init(rawValue:)) ?? .thock }
        set { set(newValue.rawValue, .tapSound) }
    }

    static var interactKeepsHand: Bool {
        get { bool(.interactKeepsHand) }
        set { set(newValue, .interactKeepsHand) }
    }

    /// Pointer mode: the hand is the everyday cursor and clicks reach apps; holding the interact key taps and draws.
    static var pointerMode: Bool {
        get { bool(.pointerMode) }
        set { set(newValue, .pointerMode) }
    }

    static var turnOnAtLaunch: Bool {
        get { bool(.turnOnAtLaunch) }
        set { set(newValue, .turnOnAtLaunch) }
    }

    static var doubleShiftClickThrough: Bool {
        get { bool(.doubleShiftClickThrough) }
        set { set(newValue, .doubleShiftClickThrough) }
    }

    static var interactKey: InteractKey {
        get { defaults.string(forKey: Key.interactKey.rawValue).flatMap(InteractKey.init(rawValue:)) ?? .option }
        set { set(newValue.rawValue, .interactKey) }
    }

    static var inkChoice: InkChoice {
        get { defaults.string(forKey: Key.inkChoice.rawValue).flatMap(InkChoice.init(rawValue:)) ?? .rainbow }
        set { set(newValue.rawValue, .inkChoice) }
    }

    /// In pointer mode, the hand fades out after the mouse rests this long, and back in when it moves.
    /// Fades the hand while the page scrolls under it, until the mouse moves.
    static var hideWhileScrolling: Bool {
        get { bool(.hideWhileScrolling) }
        set { set(newValue, .hideWhileScrolling) }
    }

    static var restFade: Bool {
        get { bool(.restFade) }
        set { set(newValue, .restFade) }
    }

    static var restFadeSeconds: Double {
        get { double(.restFadeSeconds) }
        set { set(newValue, .restFadeSeconds) }
    }

    /// During a screenshot the real cursor comes back for the crosshair; this keeps the hand on screen too.
    static var handInScreenshots: Bool {
        get { bool(.handInScreenshots) }
        set { set(newValue, .handInScreenshots) }
    }

    static var textFont: TextFont {
        get { defaults.string(forKey: Key.textFont.rawValue).flatMap(TextFont.init(rawValue:)) ?? .handwriting }
        set { set(newValue.rawValue, .textFont) }
    }

    /// The text tool's size follows the pen size: about 22, 32 and 44 points.
    static var textSize: CGFloat { (32 * CGFloat(penSize).squareRoot()).rounded() }

    /// The shape the toolbar's shape button draws: a rectangle or an ellipse.
    static var shapeTool: InkTool {
        get { defaults.string(forKey: Key.shapeTool.rawValue) == "ellipse" ? .ellipse : .rectangle }
        set { set(newValue == .ellipse ? "ellipse" : "rectangle", .shapeTool) }
    }

    /// The whiteboard last opened, which the shortcut and links open again.
    static var whiteboardStyle: WhiteboardStyle {
        get { defaults.string(forKey: Key.whiteboardStyle.rawValue).flatMap(WhiteboardStyle.init(rawValue:)) ?? .white }
        set { set(newValue.rawValue, .whiteboardStyle) }
    }

    static var showToolbar: Bool {
        get { bool(.showToolbar) }
        set { set(newValue, .showToolbar) }
    }

    /// Whether the Kapow icon is in the menu bar. When it is hidden, opening the app again shows Settings.
    static var showMenuBarIcon: Bool {
        get { bool(.showMenuBarIcon) }
        set { set(newValue, .showMenuBarIcon) }
    }

    /// How high a tap swings the stick before it comes down onto the spot: 0 presses straight down.
    static var swingHeight: Double {
        get { double(.swingHeight) }
        set { set(newValue, .swingHeight) }
    }
    static let swingHeights: [(title: String, height: Double)] = [
        ("Off", 0), ("Low", 0.5), ("Medium", 1), ("High", 1.6), ("Very high", 2.4),
    ]

    /// A ring spreads out where a tap lands, so taps show in recordings.
    static var tapRing: Bool {
        get { bool(.tapRing) }
        set { set(newValue, .tapRing) }
    }

    /// Where the toolbar's Save screenshot puts its pictures: the Desktop unless changed.
    static var screenshotFolder: URL {
        get {
            defaults.string(forKey: Key.screenshotFolder.rawValue).map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        }
        set { set(newValue.path, .screenshotFolder) }
    }

    /// Shortcuts and modifier-clicks show in a pill above the toolbar while the pointer is on.
    static var showShortcuts: Bool {
        get { bool(.showShortcuts) }
        set { set(newValue, .showShortcuts) }
    }

    static var showInkButton: Bool {
        get { bool(.showInkButton) }
        set { set(newValue, .showInkButton) }
    }

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                Log.write("launch at login change failed: \(error.localizedDescription)")
            }
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static func resetAll() {
        for key in Key.allCases {
            defaults.removeObject(forKey: key.rawValue)
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static func bool(_ key: Key) -> Bool {
        defaults.bool(forKey: key.rawValue)
    }

    private static func double(_ key: Key) -> Double {
        defaults.double(forKey: key.rawValue)
    }

    private static func set(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static func loadShortcut(_ key: Key) -> Shortcut? {
        guard let d = defaults.dictionary(forKey: key.rawValue),
              let code = d["keyCode"] as? Int, let mods = d["modifiers"] as? Int, let label = d["display"] as? String else {
            return nil
        }
        return Shortcut(keyCode: UInt32(code), modifiers: UInt32(mods), display: label)
    }

    private static func saveShortcut(_ s: Shortcut, _ key: Key) {
        set(["keyCode": Int(s.keyCode), "modifiers": Int(s.modifiers), "display": s.display], key)
    }
}
