import AppKit

let contents = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let identifier = "local.inputmethod.TanuIME"
var modes = [String: [String: Any]]()
var order = [String]()
var names = [String: String]()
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
    let image = NSImage(size: NSSize(width: 32, height: 32))
    image.lockFocus()
    let glyph = NSAttributedString(string: japanese ? "た" : "A", attributes: [
        .font: NSFont.systemFont(ofSize: 26, weight: .bold), .foregroundColor: NSColor.black
    ])
    glyph.draw(at: NSPoint(x: (32 - glyph.size().width)/2, y: (32 - glyph.size().height)/2))
    image.unlockFocus()
    try image.tiffRepresentation!.write(to: contents.appendingPathComponent("Resources/" + icon))
}
let info: [String: Any] = [
    "CFBundleIdentifier": identifier, "CFBundleName": "TanuIME", "CFBundleExecutable": "TanuIME",
    "CFBundleVersion": "1", "CFBundleShortVersionString": "0.1", "CFBundlePackageType": "APPL",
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
