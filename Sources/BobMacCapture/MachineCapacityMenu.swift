import AppKit
import CaptureCore

/// The machine rows at the top of the status menu. They are drawn by this app
/// rather than as disabled menu text, so they stay readable, and they change in
/// place while the menu is open.
@MainActor
final class MachineCapacityMenu: NSObject, NSMenuDelegate {
    var rows: [MachineCapacityRow] = [] {
        didSet {
            if rows != oldValue {
                apply()
            }
        }
    }

    /// Asks for a fresh answer each time the menu opens.
    var onOpen: () -> Void = {}

    private let menu: NSMenu
    private let now: () -> Date
    private var ageTimer: Timer?

    init(menu: NSMenu, now: @escaping () -> Date = { Date() }) {
        self.menu = menu
        self.now = now
        super.init()
        menu.delegate = self
    }

    func menuWillOpen(_ menu: NSMenu) {
        apply()
        onOpen()
        ageTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.apply()
            }
        }
        // An open menu runs the event-tracking mode, which `.common` includes.
        RunLoop.main.add(timer, forMode: .common)
        ageTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        ageTimer?.invalidate()
        ageTimer = nil
    }

    /// Shows the rows below any bob or conflict warning. The same lines keep their
    /// items, so an open menu never loses its place.
    private func apply() {
        let date = now()
        var lines = rows.map { MachineCapacityMenuLine.machine($0, at: date) }
        if let updated = MachineCapacityAge.updatedLine(rows, at: date) {
            lines.append(.caption(updated))
        }
        let columns = MachineCapacityMenuColumns(lines)
        let shown = menu.items.filter { $0.tag == StatusItemController.capacityRowTag }
        let views = shown.compactMap { $0.view as? MachineCapacityMenuLineView }
        if views.count == lines.count, shown.count == lines.count + (lines.isEmpty ? 0 : 1) {
            for (item, (view, line)) in zip(shown, zip(views, lines)) {
                item.title = line.spoken
                if view.show(line, columns: columns) {
                    menu.itemChanged(item)
                }
            }
            return
        }
        for item in shown {
            menu.removeItem(item)
        }
        guard !lines.isEmpty else {
            return
        }
        var items = lines.map { line in
            let item = NSMenuItem(title: line.spoken, action: nil, keyEquivalent: "")
            let view = MachineCapacityMenuLineView(line: line, columns: columns)
            item.view = view
            return item
        }
        items.append(.separator())
        let warnings = [StatusItemController.issueRowTag, StatusItemController.conflictRowTag]
        let start = menu.items.firstIndex { !warnings.contains($0.tag) } ?? menu.items.count
        for (offset, item) in items.enumerated() {
            item.tag = StatusItemController.capacityRowTag
            menu.insertItem(item, at: start + offset)
        }
    }
}

/// What one line of the capacity rows says.
struct MachineCapacityMenuLine: Equatable {
    struct Machine: Equatable {
        let name: String
        let hue: PomodoroHomeHue?
        let tone: MachineCapacityFace.Tone
        let headline: String
        /// The share that is free, in the colored badge.
        let percent: Int?
        let ink: MachineCapacityInk
        let detail: String?
        let auto: MachineCapacityAuto?
    }

    let machine: Machine?
    /// Small text, one line each: a machine's notes, or the age of the numbers.
    let captions: [String]
    let spoken: String

    static func machine(_ row: MachineCapacityRow, at now: Date) -> MachineCapacityMenuLine {
        var notes = [row.note]
        if case .picked(let note) = row.auto {
            notes.append(note)
        }
        return MachineCapacityMenuLine(
            machine: Machine(
                name: row.name, hue: row.hue, tone: row.face.tone, headline: row.face.headline,
                percent: row.face.freePercent, ink: row.face.ink, detail: row.detail(at: now),
                auto: row.auto),
            captions: notes.compactMap { $0 }, spoken: row.spoken(at: now))
    }

    static func caption(_ text: String) -> MachineCapacityMenuLine {
        MachineCapacityMenuLine(machine: nil, captions: [text], spoken: text)
    }

    var nameText: NSAttributedString? {
        machine.map { text($0.name, .menuFont(ofSize: 0)) }
    }

    var headlineText: NSAttributedString? {
        guard let machine else {
            return nil
        }
        let size = NSFont.menuFont(ofSize: 0).pointSize
        switch machine.tone {
        case .room:
            return text(
                machine.headline, .monospacedDigitSystemFont(ofSize: size, weight: .semibold))
        case .noRoom:
            return text(
                machine.headline, .monospacedDigitSystemFont(ofSize: size, weight: .regular))
        case .blocked:
            return text(machine.headline, .systemFont(ofSize: size, weight: .semibold), .systemRed)
        case .unknown:
            return text(machine.headline, .menuFont(ofSize: 0), .secondaryLabelColor)
        }
    }

    /// In the badge's colors for a dark or a light menu.
    func percentText(dark: Bool) -> NSAttributedString? {
        machine.flatMap { machine in
            machine.percent.map {
                text(
                    "\($0)%", MachineCapacityMenuBadge.font,
                    NSColor(srgbHex: machine.ink.colors(dark: dark).text))
            }
        }
    }

    /// The capsule's word when Bob would pick this machine.
    func pickText(dark: Bool) -> NSAttributedString? {
        guard case .picked = machine?.auto else {
            return nil
        }
        return text(
            "auto", MachineCapacityMenuBadge.font,
            NSColor(srgbHex: MachineCapacityMenuBadge.pick(dark: dark).text))
    }

    var skipText: NSAttributedString? {
        guard case .skipped(let why) = machine?.auto else {
            return nil
        }
        return text(
            why, .systemFont(ofSize: MachineCapacityMenuBadge.fontSize), .secondaryLabelColor)
    }

    var detailText: NSAttributedString? {
        machine?.detail.map {
            text(
                $0,
                .monospacedDigitSystemFont(
                    ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular))
        }
    }

    var captionTexts: [NSAttributedString] {
        captions.map {
            text(
                $0,
                .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular),
                .secondaryLabelColor)
        }
    }

    private func text(
        _ string: String, _ font: NSFont, _ color: NSColor = .labelColor
    ) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }
}

/// The two filled shapes in a row: the menu bar's badge behind the free share, and the
/// capsule on the machine Bob would pick.
enum MachineCapacityMenuBadge {
    static let height = StatusItemCapacityGlyph.Metrics.badgeHeight
    static let radius = StatusItemCapacityGlyph.Metrics.badgeRadius
    static let fontSize: CGFloat = 11
    static let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
    /// From the text to each side of its shape.
    static let percentPadding: CGFloat = 5
    static let pickPadding: CGFloat = 7

    /// Black or white, so the pick does not look like another level of fullness.
    static func pick(dark: Bool) -> (text: String, background: String) {
        dark ? ("#1D1D1F", "#F2F2F2") : ("#FFFFFF", "#1D1D1F")
    }
}

/// Where each column starts, shared by every line so the machines read as a table.
struct MachineCapacityMenuColumns: Equatable {
    /// The leading and trailing edge of AppKit's own menu text.
    static let inset: CGFloat = 14
    static let dot: CGFloat = 7
    static let name = inset + dot + 6
    static let gap: CGFloat = 14

    let headline: CGFloat
    let percent: CGFloat
    /// Every percentage badge is as wide as the widest. Zero without any.
    let percentWidth: CGFloat
    let detail: CGFloat
    /// The capsule, or why there is none.
    let auto: CGFloat

    init(_ lines: [MachineCapacityMenuLine]) {
        func widest(_ text: (MachineCapacityMenuLine) -> NSAttributedString?) -> CGFloat {
            lines.compactMap { text($0)?.size().width }.max()?.rounded(.up) ?? 0
        }
        headline = Self.name + widest(\.nameText) + Self.gap
        percent = headline + widest(\.headlineText) + Self.gap
        // An empty column takes neither width nor a gap.
        let percentText = widest { $0.percentText(dark: false) }
        percentWidth =
            percentText == 0 ? 0 : percentText + 2 * MachineCapacityMenuBadge.percentPadding
        detail = percentWidth == 0 ? percent : percent + percentWidth + Self.gap
        let detailWidth = widest(\.detailText)
        auto = detailWidth == 0 ? detail : detail + detailWidth + Self.gap
    }

    /// The trailing edge of a line's last piece, captions aside.
    func trailing(_ line: MachineCapacityMenuLine) -> CGFloat {
        if let pick = line.pickText(dark: false) {
            return auto + Self.pickWidth(pick)
        }
        if let skip = line.skipText {
            return auto + skip.size().width
        }
        return detail + (line.detailText?.size().width ?? 0)
    }

    static func pickWidth(_ text: NSAttributedString) -> CGFloat {
        text.size().width.rounded(.up) + 2 * MachineCapacityMenuBadge.pickPadding
    }
}

/// One drawn line. It takes no clicks and never highlights.
final class MachineCapacityMenuLineView: NSView {
    private static let rowHeight: CGFloat = 22
    private static let captionHeight: CGFloat = 15

    private(set) var line: MachineCapacityMenuLine
    private var columns: MachineCapacityMenuColumns
    private var idealSize: NSSize

    init(line: MachineCapacityMenuLine, columns: MachineCapacityMenuColumns) {
        self.line = line
        self.columns = columns
        idealSize = Self.size(line, columns)
        super.init(frame: NSRect(origin: .zero, size: idealSize))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        describe()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    /// Draws another line. True when the menu has to make room for it.
    func show(_ line: MachineCapacityMenuLine, columns: MachineCapacityMenuColumns) -> Bool {
        guard line != self.line || columns != self.columns else {
            return false
        }
        self.line = line
        self.columns = columns
        describe()
        needsDisplay = true
        let size = Self.size(line, columns)
        // The menu may have stretched the view, so compare what it asked for.
        guard size != idealSize else {
            return false
        }
        idealSize = size
        setFrameSize(NSSize(width: max(size.width, frame.width), height: size.height))
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if let machine = line.machine {
            let hue = CaptureEditorPalette.taskTagInk(hue: machine.hue)
            let dot = NSRect(
                x: MachineCapacityMenuColumns.inset,
                y: (Self.rowHeight - MachineCapacityMenuColumns.dot) / 2,
                width: MachineCapacityMenuColumns.dot, height: MachineCapacityMenuColumns.dot)
            if machine.tone == .unknown {
                // Hollow, so a missing answer does not depend on color.
                hue.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.75, dy: 0.75))
                ring.lineWidth = 1.5
                ring.stroke()
            } else {
                hue.setFill()
                NSBezierPath(ovalIn: dot).fill()
            }
            draw(line.nameText, x: MachineCapacityMenuColumns.name)
            draw(line.headlineText, x: columns.headline)
            if let text = line.percentText(dark: dark) {
                // The text keeps to the right, so the percent signs line up.
                drawBadge(
                    text, x: columns.percent, width: columns.percentWidth,
                    textX: columns.percent + columns.percentWidth
                        - MachineCapacityMenuBadge.percentPadding - text.size().width,
                    radius: MachineCapacityMenuBadge.radius,
                    background: machine.ink.colors(dark: dark).background)
            }
            draw(line.detailText, x: columns.detail)
            if let text = line.pickText(dark: dark) {
                drawBadge(
                    text, x: columns.auto, width: MachineCapacityMenuColumns.pickWidth(text),
                    textX: columns.auto + MachineCapacityMenuBadge.pickPadding,
                    radius: MachineCapacityMenuBadge.height / 2,
                    background: MachineCapacityMenuBadge.pick(dark: dark).background)
            }
            draw(line.skipText, x: columns.auto)
        }
        let isNote = line.machine != nil
        for (index, caption) in line.captionTexts.enumerated() {
            caption.draw(
                at: NSPoint(
                    x: isNote ? columns.headline : MachineCapacityMenuColumns.inset,
                    y: isNote
                        ? Self.rowHeight - 3 + CGFloat(index) * Self.captionHeight
                        : (Self.rowHeight - caption.size().height) / 2))
        }
    }

    private func drawBadge(
        _ text: NSAttributedString, x: CGFloat, width: CGFloat, textX: CGFloat, radius: CGFloat,
        background: String
    ) {
        let height = MachineCapacityMenuBadge.height
        // Whole points keep the edges sharp at 1x.
        let rect = NSRect(
            x: x, y: ((Self.rowHeight - height) / 2).rounded(.down), width: width, height: height)
        NSColor(srgbHex: background).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        // Digits are as high as capitals, so centering those centers the badge's text.
        let font = MachineCapacityMenuBadge.font
        let baseline = (rect.midY + font.capHeight / 2).rounded()
        text.draw(at: NSPoint(x: textX, y: baseline - font.ascender))
    }

    private func draw(_ text: NSAttributedString?, x: CGFloat) {
        guard let text else {
            return
        }
        text.draw(at: NSPoint(x: x, y: (Self.rowHeight - text.size().height) / 2))
    }

    private func describe() {
        setAccessibilityLabel(line.spoken)
        setAccessibilityValue(line.spoken)
    }

    private static func size(
        _ line: MachineCapacityMenuLine, _ columns: MachineCapacityMenuColumns
    ) -> NSSize {
        let caption = line.captionTexts.map { $0.size().width }.max() ?? 0
        guard line.machine != nil else {
            return NSSize(
                width: (caption + 2 * MachineCapacityMenuColumns.inset).rounded(.up),
                height: rowHeight)
        }
        let width =
            max(columns.trailing(line), columns.headline + caption)
            + MachineCapacityMenuColumns.inset
        return NSSize(
            width: width.rounded(.up),
            height: rowHeight + CGFloat(line.captions.count) * captionHeight)
    }
}
