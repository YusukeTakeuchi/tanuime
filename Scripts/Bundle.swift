import AppKit

// macOS fits the menu image into a square. Render both scales explicitly
// so the build machine's backing scale and display profile don't affect the icon.
func menuIcon(japanese: Bool) -> Data {
    let size = NSSize(width: 16, height: 16)
    var images = [NSBitmapImageRep]()
    let label = NSAttributedString(string: japanese ? "あ" : "A", attributes: [
        .font: NSFont.systemFont(ofSize: 32, weight: .bold)
    ])
    let line = CTLineCreateWithAttributedString(label)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

    for scale in [1, 2] {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16 * scale,
            pixelsHigh: 16 * scale, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        ctx.clear(CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))

        // Keep the ears above the rounded face and cut the mode out of its center.
        let face = CGRect(x: 0, y: 0, width: 16, height: 14)
        ctx.fillEllipse(in: CGRect(x: 0, y: 10, width: 6, height: 6))
        ctx.fillEllipse(in: CGRect(x: 10, y: 10, width: 6, height: 6))
        ctx.addPath(CGPath(roundedRect: face, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.fillPath()

        // Match the visible glyph height for both あ and A.
        let glyphScale = 11 / bounds.height
        ctx.setBlendMode(.destinationOut)
        ctx.translateBy(x: face.midX, y: face.midY)
        ctx.scaleBy(x: glyphScale, y: glyphScale)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, ctx)
        rep.size = size
        images.append(rep)
    }
    return NSBitmapImageRep.representationOfImageReps(in: images, using: .tiff, properties: [:])!
}

let contents = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let identifier = "local.inputmethod.TanuIME"
var modes = [String: [String: Any]]()
var order = [String]()
let bundleName = "TanuIME"
var names = ["CFBundleName": bundleName]
for japanese in [true, false] {
    let name = japanese ? "Japanese" : "Roman"
    let key = "com.apple.inputmethod." + name
    let icon = name + ".tiff"
    order.append(key)
    names[key] = japanese ? "TanuIME ひらがな" : "TanuIME 英数"
    modes[key] = [
        "TISIconIsTemplate": true, "TISInputSourceID": identifier + "." + name,
        "TISIntendedLanguage": japanese ? "ja" : "en",
        "tsInputModeDefaultStateKey": true, "tsInputModeIsVisibleKey": true,
        "tsInputModeJISKeyboardShortcutKey": japanese ? 1 : 3,
        "tsInputModeMenuIconFileKey": icon, "tsInputModePaletteIconFileKey": icon,
        "tsInputModePrimaryInScriptKey": japanese, "tsInputModeScriptKey": japanese ? "smJapanese" : "smRoman"
    ]
    try menuIcon(japanese: japanese).write(to: contents.appendingPathComponent("Resources/" + icon))
}
let info: [String: Any] = [
    "CFBundleIdentifier": identifier, "CFBundleName": bundleName, "CFBundleExecutable": "TanuIME",
    "CFBundleVersion": "3", "CFBundleShortVersionString": "0.1", "CFBundlePackageType": "APPL",
    "CFBundleDevelopmentRegion": "ja", "LSBackgroundOnly": true, "LSMinimumSystemVersion": "14.0",
    "InputMethodConnectionName": identifier + "_Connection",
    "InputMethodServerControllerClass": "TanuInputController",
    "TISIntendedLanguage": "ja", "tsInputMethodCharacterRepertoireKey": ["Latn", "Hira", "Kana"],
    "tsInputMethodIconFileKey": "Japanese.tiff",
    "ComponentInputModeDict": ["tsInputModeListKey": modes, "tsVisibleInputModeOrderedArrayKey": order]
]
for (file, data) in [("Info.plist", info), ("Resources/ja.lproj/InfoPlist.strings", names)] {
    try PropertyListSerialization.data(fromPropertyList: data, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent(file))
}
