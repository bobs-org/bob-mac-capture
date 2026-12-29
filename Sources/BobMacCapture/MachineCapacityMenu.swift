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
        let detail: String?
    }

    let machine: Machine?
    /// Small text: a machine's note, or the age of the numbers.
    let caption: String?
    let spoken: String

    static func machine(_ row: MachineCapacityRow, at now: Date) -> MachineCapacityMenuLine {
        MachineCapacityMenuLine(
            machine: Machine(
                name: row.name, hue: row.hue, tone: row.face.tone, headline: row.face.headline,
                detail: row.detail(at: now)),
            caption: row.note, spoken: row.spoken(at: now))
    }

    static func caption(_ text: String) -> MachineCapacityMenuLine {
        MachineCapacityMenuLine(machine: nil, caption: text, spoken: text)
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

    var detailText: NSAttributedString? {
        machine?.detail.map {
            text(
                $0,
                .monospacedDigitSystemFont(
                    ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular))
        }
    }

    var captionText: NSAttributedString? {
        caption.map {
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

/// Where each column starts, shared by every line so the machines read as a table.
struct MachineCapacityMenuColumns: Equatable {
    /// The leading and trailing edge of AppKit's own menu text.
    static let inset: CGFloat = 14
    static let dot: CGFloat = 7
    static let name = inset + dot + 6
    static let gap: CGFloat = 14

    let headline: CGFloat
    let detail: CGFloat

    init(_ lines: [MachineCapacityMenuLine]) {
        func widest(_ text: (MachineCapacityMenuLine) -> NSAttributedString?) -> CGFloat {
            lines.compactMap { text($0)?.size().width }.max()?.rounded(.up) ?? 0
        }
        headline = Self.name + widest(\.nameText) + Self.gap
        detail = headline + widest(\.headlineText) + Self.gap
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

    override func draw(_ dirtyRect: NSRect) {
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
            draw(line.detailText, x: columns.detail)
        }
        if let caption = line.captionText {
            let isNote = line.machine != nil
            caption.draw(
                at: NSPoint(
                    x: isNote ? columns.headline : MachineCapacityMenuColumns.inset,
                    y: isNote ? Self.rowHeight - 3 : (Self.rowHeight - caption.size().height) / 2))
        }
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
        let caption = line.captionText?.size().width ?? 0
        guard line.machine != nil else {
            return NSSize(
                width: (caption + 2 * MachineCapacityMenuColumns.inset).rounded(.up),
                height: rowHeight)
        }
        let row = columns.detail + (line.detailText?.size().width ?? 0)
        let width = max(row, columns.headline + caption) + MachineCapacityMenuColumns.inset
        return NSSize(
            width: width.rounded(.up),
            height: rowHeight + (line.caption == nil ? 0 : captionHeight))
    }
}
