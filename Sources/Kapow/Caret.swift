import AppKit
import ApplicationServices

/// Where the text cursor is in the app you're typing in, read through Accessibility. It works in native apps and
/// in Chromium-based ones (Chrome, Electron apps) once they're asked to build their accessibility tree. Rectangles
/// are in global screen coordinates with the origin at the top left, as Accessibility uses them.
struct Caret {
    /// The text cursor: as tall as its line, and zero or nearly zero wide.
    var rect: CGRect
    /// The character just before the cursor, when it's on the same line.
    var previous: CGRect?
    /// The part of the text field inside its window.
    var field: CGRect
    /// The text field, to tell when you've moved to another one.
    var element: AXUIElement

    private static var enabledApps = Set<pid_t>()
    private static var enhancedApps = Set<pid_t>()
    /// What the last lookup found, or why it found nothing, for the log.
    private(set) static var lastLookup = ""

    /// Nil when the focus isn't in text, is in a password field or is in Kapow itself. Slow apps can take tens of
    /// milliseconds to answer, so call it off the main thread. `pid` is the frontmost app's, and `screens` are the
    /// screens' frames, top-left origin.
    static func find(in pid: pid_t, skipping ownPid: pid_t, screens: [CGRect]) -> Caret? {
        guard pid != ownPid else {
            lastLookup = "focus is in Kapow"
            return nil
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let focused = wake(app, pid) else {
            lastLookup = "no focused element in pid \(pid)"
            return nil
        }
        let role = string(focused, kAXRoleAttribute) ?? "?"
        guard string(focused, kAXSubroleAttribute) != kAXSecureTextFieldSubrole else {
            lastLookup = "password field"
            return nil
        }
        let usable: (CGRect) -> Bool = { r in
            r.height >= 4 && r.height <= 400 && r.width >= 0 && r.width < r.height * 4
                && screens.contains { $0.intersects(r.insetBy(dx: -1, dy: -1)) }
        }
        let char: (CGRect?) -> CGRect? = { r in r.flatMap { usable($0) && $0.width > 0.5 ? $0 : nil } }

        var caret: CGRect?, previous: CGRect?, next: CGRect?
        if let selection = range(focused) {
            let at = selection.location + selection.length
            caret = bounds(focused, CFRange(location: at, length: 0)).flatMap { usable($0) ? $0 : nil }
            previous = at > 0 ? char(bounds(focused, CFRange(location: at - 1, length: 1))) : nil
            next = char(bounds(focused, CFRange(location: at, length: 1)))
        }
        // Chromium's web content has no bounds by character index, only by text marker, the way VoiceOver reads it.
        if caret == nil && previous == nil && next == nil, let markers = markerBounds(focused) {
            // On an empty line Chromium gives the whole line's box, with the cursor at its start.
            caret = markers.caret.map { CGRect(x: $0.minX, y: $0.minY, width: 0, height: $0.height) }.flatMap { usable($0) ? $0 : nil }
            previous = char(markers.previous)
            next = char(markers.next)
        }
        // A character on the cursor's line gives the line's height and place, which some apps (Notes) get wrong
        // for the cursor itself. One on another line, like the end of the line before a Return, doesn't count.
        let sameLine: (CGRect?) -> CGRect? = { r in
            guard let r = r, let c = caret else {
                return r
            }
            return abs(r.midY - c.midY) < r.height * 0.75 ? r : nil
        }
        previous = sameLine(previous)
        next = sameLine(next)
        if let line = previous ?? next {
            let x = previous?.maxX ?? caret?.minX ?? line.minX
            caret = CGRect(x: x, y: line.minY, width: 0, height: line.height)
        }
        guard var c = caret else {
            let m = markerBounds(focused)
            let marked = m.map { "caret \($0.caret.map { "\($0)" } ?? "none") previous \($0.previous.map { "\($0)" } ?? "none")" } ?? "no marker range"
            lastLookup = "no usable bounds on \(role) in pid \(pid); markers: \(marked)"
            return nil
        }
        if let p = previous, p.maxX > c.minX + c.height {
            previous = nil
        }

        var field = frame(focused) ?? c.insetBy(dx: -c.height * 12, dy: 0)
        if let window = element(focused, kAXWindowAttribute), let w = frame(window) {
            let inside = field.intersection(w)
            field = inside.isNull ? w : inside
        }
        // Single-line fields, like Safari's address bar, can report an odd height for the cursor, but their text
        // always sits in the middle of the field.
        if [kAXTextFieldRole, kAXComboBoxRole].contains(role), field.height < 60, abs(field.midY - c.midY) < field.height {
            let height = min(max(c.height, field.height * 0.5), field.height)
            c = CGRect(x: c.minX, y: field.midY - height / 2, width: 0, height: height)
            previous = previous.map { CGRect(x: $0.minX, y: c.minY, width: $0.width, height: height) }
        }
        // A cursor far outside its own field is left over from before a scroll or a move.
        guard field.insetBy(dx: -c.height * 2, dy: -c.height * 2).contains(CGPoint(x: c.midX, y: c.midY)) else {
            lastLookup = "cursor \(c) outside field \(field)"
            return nil
        }
        lastLookup = "found \(role) cursor \(c) previous \(previous.map { "\($0)" } ?? "none")"
        return Caret(rect: c, previous: previous, field: field, element: focused)
    }

    /// Asks an app to describe its text fields, which Chromium-based apps do only when asked and take a second or
    /// two to start. Called when an app comes to the front, so it's ready by the time you type. Returns the
    /// focused element, if there is one yet.
    @discardableResult
    static func wake(_ app: AXUIElement, _ pid: pid_t) -> AXUIElement? {
        if !enabledApps.contains(pid) {
            // Electron apps build their accessibility tree only when asked to.
            enabledApps.insert(pid)
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        if let focused = element(app, kAXFocusedUIElementAttribute) {
            return focused
        }
        // Chrome ignores the Electron flag and builds its tree for the one VoiceOver sets. Only apps that show no
        // focus at all get it, as it can slow down window animations in apps that don't need it.
        if !enhancedApps.contains(pid) {
            enhancedApps.insert(pid)
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        return nil
    }

    private static func value(_ e: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success ? value : nil
    }

    private static func element(_ e: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let v = value(e, attribute), CFGetTypeID(v) == AXUIElementGetTypeID() else {
            return nil
        }
        return (v as! AXUIElement)
    }

    private static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        value(e, attribute) as? String
    }

    private static func axValue(_ v: CFTypeRef?) -> AXValue? {
        guard let v = v, CFGetTypeID(v) == AXValueGetTypeID() else {
            return nil
        }
        return (v as! AXValue)
    }

    private static func range(_ e: AXUIElement) -> CFRange? {
        var r = CFRange()
        guard let v = axValue(value(e, kAXSelectedTextRangeAttribute)), AXValueGetValue(v, .cfRange, &r), r.location >= 0 else {
            return nil
        }
        return r
    }

    private static func bounds(_ e: AXUIElement, _ range: CFRange) -> CGRect? {
        var range = range
        guard let param = AXValueCreate(.cfRange, &range) else {
            return nil
        }
        var out: CFTypeRef?
        var rect = CGRect.zero
        guard AXUIElementCopyParameterizedAttributeValue(e, kAXBoundsForRangeParameterizedAttribute as CFString, param, &out) == .success,
              let v = axValue(out), AXValueGetValue(v, .cgRect, &rect) else {
            return nil
        }
        return rect
    }

    /// The cursor and the characters on either side of it, by text marker.
    private static func markerBounds(_ e: AXUIElement) -> (caret: CGRect?, previous: CGRect?, next: CGRect?)? {
        guard let selected = value(e, "AXSelectedTextMarkerRange"), CFGetTypeID(selected) == AXTextMarkerRangeGetTypeID() else {
            return nil
        }
        let end = AXTextMarkerRangeCopyEndMarker(selected as! AXTextMarkerRange)
        let caret = markerRect(e, selected)
        let span: (CFTypeRef?, Bool) -> CGRect? = { other, before in
            guard let other = other else {
                return nil
            }
            let pair = (before ? [other, end] : [end, other]) as CFArray
            return parameter(e, "AXTextMarkerRangeForUnorderedTextMarkers", pair).flatMap { markerRect(e, $0) }
        }
        let previous = span(parameter(e, "AXPreviousTextMarkerForTextMarker", end), true)
        let next = span(parameter(e, "AXNextTextMarkerForTextMarker", end), false)
        return (caret, previous, next)
    }

    private static func parameter(_ e: AXUIElement, _ attribute: String, _ param: CFTypeRef) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(e, attribute as CFString, param, &out) == .success ? out : nil
    }

    private static func markerRect(_ e: AXUIElement, _ range: CFTypeRef) -> CGRect? {
        var rect = CGRect.zero
        guard let v = axValue(parameter(e, "AXBoundsForTextMarkerRange", range)), AXValueGetValue(v, .cgRect, &rect) else {
            return nil
        }
        return rect
    }

    private static func frame(_ e: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p = axValue(value(e, kAXPositionAttribute)), AXValueGetValue(p, .cgPoint, &origin),
              let s = axValue(value(e, kAXSizeAttribute)), AXValueGetValue(s, .cgSize, &size),
              size.width > 0, size.height > 0 else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }
}
