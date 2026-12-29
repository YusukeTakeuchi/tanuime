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

enum CompositionDisplay {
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
