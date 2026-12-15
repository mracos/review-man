import AppKit

/// Monospaced system fonts, made once per size and weight. Swift imports
/// `NSFont.monospacedSystemFont` as never nil, but it has come back nil while
/// the machine was under heavy load, and drawing text with a nil font raises
/// an exception that ends the app. A nil result falls back to the user's
/// fixed-pitch font, and is not cached, so a later call can get the real one.
enum MonospacedFont {
    private struct Key: Hashable {
        let size: CGFloat
        let weight: CGFloat
    }

    private static var cache: [Key: NSFont] = [:]
    private static let lock = NSLock()

    static func font(ofSize size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = Key(size: size, weight: weight.rawValue)
        lock.lock()
        defer { lock.unlock() }
        if let font = cache[key] { return font }
        let system = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        guard !isMissing(system) else {
            return NSFont.userFixedPitchFont(ofSize: size) ?? NSFont.systemFont(ofSize: size)
        }
        cache[key] = system
        return system
    }

    /// True when a font Swift believes is non-optional is actually nil;
    /// reads the reference's bits without touching the object.
    static func isMissing(_ font: NSFont) -> Bool {
        Int(bitPattern: Unmanaged.passUnretained(font).toOpaque()) == 0
    }
}
