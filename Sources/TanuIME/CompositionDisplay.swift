import AppKit

extension Session {
    // The client indexes the converted text in UTF-16, not the kana reading.
    var markedText: NSAttributedString {
        guard !parts.isEmpty else { return NSAttributedString(string: display) }
        let text = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            let style: NSUnderlineStyle = index == active ? .thick : .single
            text.append(NSAttributedString(string: part.value, attributes: [
                .markedClauseSegment: index,
                .underlineStyle: style.rawValue
            ]))
        }
        return text
    }

    var readingHeader: NSAttributedString {
        CompositionDisplay.header(parts.map(\.reading), active: active)
    }
}

extension Choice {
    var displayAnnotation: String? {
        let marker: String
        switch placement {
        case .normal: return detailAnnotation
        case .pinned: marker = "📌"
        case .demoted: marker = "↓"
        }
        return detailAnnotation.map { marker + "  " + $0 } ?? marker
    }

    private var detailAnnotation: String? {
        if !text.isEmpty {
            if text.allSatisfy({ $0.isASCII && $0.isNumber }) { return annotation ?? "半角" }
            if text.allSatisfy({ ("０"..."９").contains($0) }) { return annotation ?? "全角" }
        }
        let symbols = text.compactMap { c -> String? in
            guard let width = CompositionDisplay.symbolWidth(c) else { return nil }
            return text.count == 1 ? width : "\(c) \(width)"
        }
        guard !symbols.isEmpty else { return annotation }
        return (symbols + [annotation].compactMap { $0 }).joined(separator: "  ")
    }
}

enum CompositionDisplay {
    static func symbolWidth(_ character: Character) -> String? {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return nil }
        switch scalar.value {
        case 0x21...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E, 0xA5,
             0xFF61...0xFF65, 0xFF70, 0xFFE8...0xFFEE:
            return "半角"
        case 0x3001...0x3003, 0x3008...0x3011, 0x3014...0x301F, 0x3030, 0x30FB, 0x30FC,
             0xFF01...0xFF0F, 0xFF1A...0xFF20, 0xFF3B...0xFF40, 0xFF5B...0xFF60, 0xFFE0...0xFFE6:
            return "全角"
        default: return nil
        }
    }

    // Keep both boundaries of the active reading visible even for long sentences.
    static func header(_ readings: [String], active: Int) -> NSAttributedString {
        let result = NSMutableAttributedString()
        guard readings.indices.contains(active) else { return result }
        let context: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor
        ]
        let before = readings.prefix(active).joined(separator: " │ ")
        let after = readings.dropFirst(active + 1).joined(separator: " │ ")
        let key = readings[active]
        if !before.isEmpty {
            let left = before.count > 6 ? "…" + before.suffix(5) : before
            result.append(NSAttributedString(string: left + "  ", attributes: context))
        }
        let focus = key.count > 13 ? key.prefix(6) + "…" + key.suffix(6) : Substring(key)
        result.append(NSAttributedString(string: " \(focus) ", attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .bold),
            .foregroundColor: NSColor.labelColor,
            .backgroundColor: NSColor.systemBlue.withAlphaComponent(0.22),
            .underlineStyle: NSUnderlineStyle.thick.rawValue,
            .underlineColor: NSColor.systemBlue
        ]))
        if !after.isEmpty {
            let right = after.count > 6 ? after.prefix(5) + "…" : after
            result.append(NSAttributedString(string: "  " + right, attributes: context))
        }
        return result
    }
}
