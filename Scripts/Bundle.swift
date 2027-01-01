import AppKit

// macOS fits the menu image into a square. Render both scales explicitly
// so the build machine's backing scale and display profile don't affect the icon.
func menuIcon(japanese: Bool) -> Data {
    let size = NSSize(width: 16, height: 16)
    var images = [NSBitmapImageRep]()
    let label = NSAttributedString(string: japanese ? "あ" : "A", attributes: [
        .font: NSFont.systemFont(ofSize: japanese ? 9 : 10, weight: .bold)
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
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
        }

        // Stagger the face and mode glyph to preserve the tanuki's proportions.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 5)
        ctx.scaleBy(x: 0.72, y: 0.68)
        // Rounded ears and a wide, low cheek line. Cutouts show the menu background.
        oval(0.5, 8.8, 4.7, 4.7)
        oval(9.8, 8.8, 4.7, 4.7)
        oval(0, 0.6, 15, 11.5)
        // A leaf tucked between the ears.
        ctx.move(to: CGPoint(x: 5.4, y: 12.7))
        ctx.addQuadCurve(to: CGPoint(x: 10.1, y: 15.4), control: CGPoint(x: 6, y: 15.9))
        ctx.addQuadCurve(to: CGPoint(x: 5.4, y: 12.7), control: CGPoint(x: 9.4, y: 12.3))
        ctx.fillPath()
        ctx.setBlendMode(.clear)
        oval(1, 1.7, 13, 6.5)
        ctx.setBlendMode(.normal)
        for side: CGFloat in [-1, 1] {
            ctx.saveGState()
            ctx.translateBy(x: 7.5 + side * 3.6, y: 6.6)
            ctx.rotate(by: -side * 0.53)
            oval(-3.5, -2.1, 7, 4.2)
            ctx.restoreGState()
        }
        oval(6, 2.8, 3, 2)
        ctx.setBlendMode(.clear)
        oval(3.6, 6, 1.95, 2.1)
        oval(9.45, 6, 1.95, 2.1)
        ctx.setBlendMode(.normal)
        ctx.restoreGState()
        let labelOrigin = CGPoint(x: 11.85 - bounds.midX, y: 4.25 - bounds.midY)
        ctx.textMatrix = .identity
        ctx.textPosition = labelOrigin
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.setTextDrawingMode(.fillStroke)
        ctx.setLineWidth(1.5)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        ctx.textPosition = labelOrigin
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
