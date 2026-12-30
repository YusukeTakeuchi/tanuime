import AppKit

private final class CandidateButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// Keep keyboard focus in the client even when a row is clicked.
final class CandidatePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private var choose: ((Int) -> Void)?
    private let header = NSTextField(labelWithString: "")
    private let footer = NSTextField(labelWithString: "")
    private let rows = (0..<9).map { _ in CandidateButton() }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let body = NSVisualEffectView()
        body.material = .popover
        body.state = .active
        body.wantsLayer = true
        body.layer?.cornerRadius = 10
        body.layer?.masksToBounds = true
        contentView = body
        for (offset, row) in rows.enumerated() {
            row.tag = offset
            row.isBordered = false
            row.alignment = .left
            row.lineBreakMode = .byTruncatingTail
            row.wantsLayer = true
            row.layer?.cornerRadius = 5
            row.target = self
            row.action = #selector(clicked(_:))
            body.addSubview(row)
        }
        header.lineBreakMode = .byClipping
        body.addSubview(header)
        footer.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        footer.textColor = .secondaryLabelColor
        footer.alignment = .right
        body.addSubview(footer)
    }

    @objc private func clicked(_ row: NSButton) { choose?(row.tag) }

    func dismiss() {
        choose = nil
        orderOut(nil)
    }

    static func frame(size: NSSize, anchor: NSRect, screen: NSRect, preferAbove: Bool = false) -> NSRect {
        let below = anchor.minY - 4 - size.height
        let above = anchor.maxY + 4
        let fitsAbove = above + size.height <= screen.maxY
        let y = (preferAbove && fitsAbove) || below < screen.minY ? above : below
        return NSRect(x: max(screen.minX, min(anchor.minX, screen.maxX - size.width)),
                      y: max(screen.minY, min(y, screen.maxY - size.height)),
                      width: size.width, height: size.height)
    }

    static func configurePreview(_ label: NSTextField, text: String) -> NSSize {
        label.lineBreakMode = .byTruncatingTail
        label.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.labelColor
        ])
        // NSTextField needs space for its internal insets as well as the glyphs.
        return NSSize(width: min(420, ceil(label.fittingSize.width) + 20), height: 30)
    }

    func showPreview(_ text: String, at anchor: NSRect, clientLevel: Int) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor.origin) }) else {
            dismiss()
            return
        }
        choose = nil
        ignoresMouseEvents = true
        level = .init(rawValue: max(NSWindow.Level.popUpMenu.rawValue, clientLevel + 1))
        for row in rows { row.isHidden = true }
        footer.isHidden = true
        let size = Self.configurePreview(header, text: text)
        setFrame(Self.frame(size: size, anchor: anchor, screen: screen.visibleFrame, preferAbove: true), display: false)
        header.frame = NSRect(x: 10, y: 5, width: size.width - 20, height: 20)
        if !isVisible { orderFrontRegardless() }
    }

    func show(_ segment: Session.Segment, reading: NSAttributedString, at anchor: NSRect, clientLevel: Int,
              choose: @escaping (Int) -> Void) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor.origin) })
                ?? NSScreen.main else { return }
        self.choose = choose
        ignoresMouseEvents = false
        header.lineBreakMode = .byClipping
        footer.isHidden = false
        level = .init(rawValue: max(NSWindow.Level.popUpMenu.rawValue, clientLevel + 1))
        let page = segment.page
        let font = NSFont.systemFont(ofSize: 15)
        let annotationFont = NSFont.systemFont(ofSize: 12)
        let longest = segment.choices[page].map { choice in
            let width = (choice.text as NSString).size(withAttributes: [.font: font]).width
            guard let note = choice.displayAnnotation else { return width }
            return width + (("   " + note) as NSString).size(withAttributes: [.font: annotationFont]).width
        }.max() ?? 0
        header.attributedStringValue = reading
        let headerHeight: CGFloat = 32
        let size = NSSize(width: min(420, max(170, ceil(longest) + 62, ceil(reading.size().width) + 28)),
                          height: CGFloat(page.count * 27 + 32) + headerHeight)
        setFrame(Self.frame(size: size, anchor: anchor, screen: screen.visibleFrame), display: false)
        header.frame = NSRect(x: 9, y: size.height - 31, width: size.width - 18, height: 23)
        for row in rows {
            row.isHidden = row.tag >= page.count
            guard !row.isHidden else { continue }
            let index = page.lowerBound + row.tag
            let selected = index == segment.index
            let choice = segment.choices[index]
            let title = NSMutableAttributedString(string: "  \(row.tag + 1)    ", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: selected ? NSColor.white : .secondaryLabelColor
            ])
            title.append(NSAttributedString(string: choice.text, attributes: [
                .font: font, .foregroundColor: selected ? NSColor.white : .labelColor
            ]))
            if let note = choice.displayAnnotation {
                title.append(NSAttributedString(string: "   " + note, attributes: [
                    .font: annotationFont,
                    .foregroundColor: selected ? NSColor.white : .secondaryLabelColor
                ]))
            }
            row.attributedTitle = title
            row.frame = NSRect(x: 5, y: size.height - headerHeight - 5 - CGFloat(row.tag + 1) * 27,
                               width: size.width - 10, height: 27)
            row.layer?.backgroundColor = selected ? NSColor.systemBlue.cgColor : nil
        }
        footer.stringValue = "\(segment.index + 1) / \(segment.choices.count)"
        footer.frame = NSRect(x: 8, y: 5, width: size.width - 18, height: 16)
        if !isVisible { orderFrontRegardless() }
    }
}
