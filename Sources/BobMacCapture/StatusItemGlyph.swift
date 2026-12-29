import AppKit
import CaptureCore

/// The menu-bar mark for Bob Mac Capture: a geometric lowercase "b" (a vertical
/// stem plus a circular bowl, both one stroke weight) with a solid bullet
/// centered in the bowl.
///
/// The mark reads as "b" for Bob at a glance, and the bowl-plus-bullet doubles
/// as a target: the bullet is the captured thought, since every capture becomes
/// a bullet in the vault. It is drawn in code as a monochrome template image,
/// so AppKit tints it for light and dark menu bars, Liquid Glass wallpapers,
/// and the highlighted (menu-open) state, and it stays crisp at 1x, 2x, and 3x
/// with no bundled assets. (SwiftPM resources would break the hand-assembled,
/// codesigned `.app`; `Scripts/bundle.sh` copies only the executable and
/// `Info.plist`, so drawing in code is the reliability choice.)
enum StatusItemGlyph {
    /// Which glyph variant to draw.
    enum State: Equatable {
        /// The resting bullet-b, shown while `bob` resolves.
        case ready
        /// The stem and bowl are unchanged; the bullet becomes a "!".
        case bobUnresolved
    }

    /// Every number from the design table, in a y-down 18x18pt canvas.
    enum Metrics {
        /// Canvas edge length in points.
        static let canvasLength: CGFloat = 18
        /// Shared stroke weight, matching the menu bar's SF Symbol weight.
        static let strokeWidth: CGFloat = 1.5
        /// Stem endpoints. Ink top is y = 2.5 via the round cap.
        static let stemTop = CGPoint(x: 4.25, y: 3.25)
        static let stemBottom = CGPoint(x: 4.25, y: 10.0)
        /// Bowl center and centerline radius (outer 5.5, counter 4.0).
        static let bowlCenter = CGPoint(x: 9.0, y: 10.0)
        static let bowlRadius: CGFloat = 4.75
        /// Resting bullet radius.
        static let bulletRadius: CGFloat = 1.6
        /// Alert bar endpoints and width (ink y 7.0-10.5 via the round caps).
        static let alertBarTop = CGPoint(x: 9.0, y: 7.7)
        static let alertBarBottom = CGPoint(x: 9.0, y: 9.8)
        static let alertBarWidth: CGFloat = 1.4
        /// Alert dot center and radius.
        static let alertDotCenter = CGPoint(x: 9.0, y: 12.2)
        static let alertDotRadius: CGFloat = 0.8
        /// Inner radius of the stroked bowl.
        static let counterRadius: CGFloat = 4.0
        /// Wake-beacon accessory: a small amber badge in the top-right corner.
        static let beaconCenter = CGPoint(x: 14.2, y: 4.2)
        static let beaconRadius: CGFloat = 3.3
        static let beaconFontSize: CGFloat = 6.5
        /// Conflict badge: a red pill in the bottom-right corner, below the
        /// amber badge's feet. Two characters widen it to the left.
        static let conflictTrailing: CGFloat = 17.8
        static let conflictTop: CGFloat = 10.2
        static let conflictHeight: CGFloat = 7.4
        static let conflictFontSize: CGFloat = 6.5
        static let conflictWideFontSize: CGFloat = 5.5
        /// Union of all ink in either state.
        static let inkBounds = NSRect(x: 3.5, y: 2.5, width: 11, height: 13)
    }

    /// Draws the glyph for `state`, tinted by AppKit as a template image.
    /// `bulletRadius` varies only during the capture-landed pulse. The machines'
    /// digits are part of the template, so macOS tints them exactly like the "b"
    /// on any menu bar. Everything with its own color is drawn separately.
    static func image(
        for state: State,
        bulletRadius: CGFloat = Metrics.bulletRadius,
        cells: [StatusItemCapacityCell] = []
    ) -> NSImage {
        let size = StatusItemLayout.contentSize(cells)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            let stem = NSBezierPath()
            stem.move(to: Metrics.stemTop)
            stem.line(to: Metrics.stemBottom)
            stem.lineWidth = Metrics.strokeWidth
            stem.lineCapStyle = .round
            stem.stroke()

            let bowlSide = Metrics.bowlRadius * 2
            let bowlRect = NSRect(
                x: Metrics.bowlCenter.x - Metrics.bowlRadius,
                y: Metrics.bowlCenter.y - Metrics.bowlRadius,
                width: bowlSide,
                height: bowlSide
            )
            let bowl = NSBezierPath(ovalIn: bowlRect)
            bowl.lineWidth = Metrics.strokeWidth
            bowl.stroke()

            switch state {
            case .ready:
                let bulletSide = bulletRadius * 2
                let bulletRect = NSRect(
                    x: Metrics.bowlCenter.x - bulletRadius,
                    y: Metrics.bowlCenter.y - bulletRadius,
                    width: bulletSide,
                    height: bulletSide
                )
                NSBezierPath(ovalIn: bulletRect).fill()
            case .bobUnresolved:
                let bar = NSBezierPath()
                bar.move(to: Metrics.alertBarTop)
                bar.line(to: Metrics.alertBarBottom)
                bar.lineWidth = Metrics.alertBarWidth
                bar.lineCapStyle = .round
                bar.stroke()

                let dotSide = Metrics.alertDotRadius * 2
                let dotRect = NSRect(
                    x: Metrics.alertDotCenter.x - Metrics.alertDotRadius,
                    y: Metrics.alertDotCenter.y - Metrics.alertDotRadius,
                    width: dotSide,
                    height: dotSide
                )
                NSBezierPath(ovalIn: dotRect).fill()
            }
            StatusItemCapacityGlyph.drawTemplateText(cells)

            return true
        }
        image.isTemplate = true
        let label = StatusItemPresentation(isBobResolved: state == .ready)
        image.accessibilityDescription = label.accessibilityLabel
        return image
    }
}

/// One machine beside the "b": what Bob says about it, reduced to what is drawn.
struct StatusItemCapacityCell: Equatable {
    let glance: String
    let tone: MachineCapacityFace.Tone
    let fill: Double?
    let hue: PomodoroHomeHue?

    init(_ row: MachineCapacityRow) {
        glance = row.face.glance
        tone = row.face.tone
        fill = row.face.fill
        hue = row.hue
    }
}

/// Where everything in the status item sits. The template image, the badges, and
/// the gauges all take their place from here, so they cannot drift apart.
enum StatusItemLayout {
    /// Room on each side of the content once the item is wider than a square.
    static let margin: CGFloat = 2
    /// From the "b" canvas to the first machine, clear of the red badge.
    static let leadingGap: CGFloat = 3
    static let cellGap: CGFloat = 5
    static let cellWidth: CGFloat = 14

    /// The size of the "b" and its cells. Without cells it is the "b" alone.
    static func contentSize(_ cells: [StatusItemCapacityCell]) -> NSSize {
        let canvas = StatusItemGlyph.Metrics.canvasLength
        return NSSize(width: cellRects(cells).last?.maxX ?? canvas, height: canvas)
    }

    /// The status item's length: today's square until there is a machine to show.
    static func itemLength(_ cells: [StatusItemCapacityCell]) -> CGFloat {
        cells.isEmpty ? NSStatusItem.squareLength : contentSize(cells).width + 2 * margin
    }

    /// The content within the button, centered as AppKit centers the button's image.
    static func contentRect(in bounds: NSRect, cells: [StatusItemCapacityCell]) -> NSRect {
        let size = contentSize(cells)
        return NSRect(
            x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
            width: size.width, height: size.height)
    }

    /// The 18-point "b", which the badges belong to.
    static func glyphRect(in bounds: NSRect, cells: [StatusItemCapacityCell]) -> NSRect {
        let canvas = StatusItemGlyph.Metrics.canvasLength
        let content = contentRect(in: bounds, cells: cells)
        return NSRect(x: content.minX, y: content.minY, width: canvas, height: canvas)
    }

    /// One column per machine, in the content's own coordinates.
    static func cellRects(_ cells: [StatusItemCapacityCell]) -> [NSRect] {
        let canvas = StatusItemGlyph.Metrics.canvasLength
        var x = canvas + leadingGap
        return cells.map { cell in
            let text = StatusItemCapacityGlyph.text(cell, color: .black).size().width
            let width = max(cellWidth, text.rounded(.up))
            defer { x += width + cellGap }
            return NSRect(x: x, y: 0, width: width, height: canvas)
        }
    }
}

/// The machine cells: a number over a thin gauge that fills with free room.
enum StatusItemCapacityGlyph {
    /// All in the same y-down canvas as the "b", whose ink spans y 2.5 to 15.5.
    enum Metrics {
        static let fontSize: CGFloat = 12
        static let baseline: CGFloat = 11
        static let gaugeTop: CGFloat = 13
        static let gaugeHeight: CGFloat = 2
        /// Opacity of a number that offers no room.
        static let dimmed: CGFloat = 0.55
        /// Opacity of the gauge's empty part.
        static let track: CGFloat = 0.3
    }

    private static func font(_ tone: MachineCapacityFace.Tone) -> NSFont {
        .monospacedDigitSystemFont(
            ofSize: Metrics.fontSize, weight: tone == .blocked ? .bold : .semibold)
    }

    static func text(_ cell: StatusItemCapacityCell, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: cell.glance, attributes: [.font: font(cell.tone), .foregroundColor: color])
    }

    /// The numbers macOS tints. A blocked machine's "!" keeps its own color instead.
    static func drawTemplateText(_ cells: [StatusItemCapacityCell]) {
        for (cell, rect) in zip(cells, StatusItemLayout.cellRects(cells))
        where cell.tone != .blocked {
            let alpha = cell.tone == .room ? 1 : Metrics.dimmed
            draw(cell, color: .black.withAlphaComponent(alpha), in: rect)
        }
    }

    /// The gauges and the "!", over the template image. Colors are for `appearance`.
    static func colorImage(
        _ cells: [StatusItemCapacityCell], appearance: NSAppearance
    ) -> NSImage {
        let image = NSImage(size: StatusItemLayout.contentSize(cells), flipped: true) { _ in
            appearance.performAsCurrentDrawingAppearance {
                for (cell, rect) in zip(cells, StatusItemLayout.cellRects(cells)) {
                    if cell.tone == .blocked {
                        draw(cell, color: .systemRed, in: rect)
                    }
                    if let fill = cell.fill {
                        drawGauge(fill, hue: cell.hue, in: rect)
                    }
                }
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Filled width of a gauge. It looks empty or full only when it is.
    static func filledWidth(_ fill: Double, of width: CGFloat) -> CGFloat {
        switch fill {
        case ...0: return 0
        case 1...: return width
        default: return min(max(width * CGFloat(fill), 1), width - 1)
        }
    }

    private static func draw(_ cell: StatusItemCapacityCell, color: NSColor, in rect: NSRect) {
        let text = text(cell, color: color)
        // In a flipped context the text hangs from its ascender.
        text.draw(
            at: NSPoint(
                x: rect.midX - text.size().width / 2,
                y: Metrics.baseline - font(cell.tone).ascender))
    }

    private static func drawGauge(_ fill: Double, hue: PomodoroHomeHue?, in rect: NSRect) {
        let ink = CaptureEditorPalette.taskTagInk(hue: hue)
        let track = NSRect(
            x: rect.minX, y: Metrics.gaugeTop, width: rect.width, height: Metrics.gaugeHeight)
        ink.withAlphaComponent(Metrics.track).setFill()
        track.fill(using: .sourceOver)
        var filled = track
        filled.size.width = filledWidth(fill, of: track.width)
        ink.setFill()
        filled.fill(using: .sourceOver)
    }
}

/// The amber wake badge is a separate non-template image layered over the
/// menu-bar button's template glyph, so AppKit can tint the base independently.
enum StatusItemBeaconGlyph {
    static func image(count: Int) -> NSImage {
        let size = NSSize(
            width: StatusItemGlyph.Metrics.canvasLength,
            height: StatusItemGlyph.Metrics.canvasLength
        )
        let image = NSImage(size: size, flipped: true) { _ in
            guard count > 0 else { return true }
            NSColor.systemOrange.setFill()
            let radius = StatusItemGlyph.Metrics.beaconRadius
            let center = StatusItemGlyph.Metrics.beaconCenter
            let bells = [-1.0, 1.0].map { offset in
                NSRect(x: center.x + offset * 1.55 - 0.7, y: 0.55, width: 1.4, height: 1.5)
            }
            for bell in bells {
                NSBezierPath(ovalIn: bell).fill()
            }
            NSColor.systemOrange.setStroke()
            let feet = NSBezierPath()
            feet.move(to: NSPoint(x: center.x - 1.45, y: 6.55))
            feet.line(to: NSPoint(x: center.x - 2.05, y: 7.9))
            feet.move(to: NSPoint(x: center.x + 1.45, y: 6.55))
            feet.line(to: NSPoint(x: center.x + 2.05, y: 7.9))
            feet.lineWidth = 0.9
            feet.lineCapStyle = .round
            feet.stroke()
            NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - radius,
                    y: center.y - radius,
                    width: radius * 2,
                    height: radius * 2
                )
            ).fill()

            let label = count > 99 ? "99+" : "\(count)"
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let text = NSAttributedString(
                string: label,
                attributes: [
                    .font: NSFont.boldSystemFont(ofSize: StatusItemGlyph.Metrics.beaconFontSize),
                    .foregroundColor: NSColor.white,
                    .paragraphStyle: paragraph,
                ]
            )
            let textSize = text.size()
            text.draw(
                at: NSPoint(
                    x: center.x - textSize.width / 2,
                    y: center.y - textSize.height / 2 + 0.5
                ))
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// What the red conflict badge draws. Hollow while the last check failed.
struct StatusItemConflictBadge: Equatable {
    let text: String
    let isStale: Bool

    init(_ alarm: ConflictAlarm) {
        text = alarm.badgeText
        isStale = alarm.isStale
    }
}

/// The red conflict badge, a separate layer for the same reason as the amber one.
enum StatusItemConflictGlyph {
    static func image(_ badge: StatusItemConflictBadge) -> NSImage {
        typealias Metrics = StatusItemGlyph.Metrics
        let size = NSSize(width: Metrics.canvasLength, height: Metrics.canvasLength)
        let image = NSImage(size: size, flipped: true) { _ in
            let red = NSColor(conflictHex: ConflictTone.fillHex)
            let isWide = badge.text.count > 1
            let text = NSAttributedString(
                string: badge.text,
                attributes: [
                    .font: NSFont.boldSystemFont(
                        ofSize: isWide ? Metrics.conflictWideFontSize : Metrics.conflictFontSize),
                    .foregroundColor: badge.isStale ? red : NSColor.white,
                ]
            )
            let textSize = text.size()
            let width = isWide ? textSize.width + 1.6 : Metrics.conflictHeight
            let rect = NSRect(
                x: Metrics.conflictTrailing - width, y: Metrics.conflictTop,
                width: width, height: Metrics.conflictHeight)
            let radius = Metrics.conflictHeight / 2
            red.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            if badge.isStale {
                let inner = rect.insetBy(dx: 0.9, dy: 0.9)
                NSColor.white.setFill()
                NSBezierPath(
                    roundedRect: inner, xRadius: inner.height / 2, yRadius: inner.height / 2
                ).fill()
            }
            text.draw(
                at: NSPoint(
                    x: rect.midX - textSize.width / 2,
                    y: rect.midY - textSize.height / 2 + 0.5))
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Mouse-transparent overlay for the colored badges and gauges. The status-item button
/// continues to own the template glyph and all click/accessibility behavior.
@MainActor
final class StatusItemBeaconAccessoryView: NSView {
    var count = 0 {
        didSet {
            badgeDidChange()
        }
    }

    var conflict: StatusItemConflictBadge? {
        didSet {
            badgeDidChange()
        }
    }

    var cells: [StatusItemCapacityCell] = [] {
        didSet {
            badgeDidChange()
        }
    }

    private func badgeDidChange() {
        isHidden = count <= 0 && conflict == nil && cells.isEmpty
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        if !cells.isEmpty {
            StatusItemCapacityGlyph.colorImage(cells, appearance: effectiveAppearance)
                .draw(in: StatusItemLayout.contentRect(in: bounds, cells: cells))
        }
        let glyphRect = StatusItemLayout.glyphRect(in: bounds, cells: cells)
        if count > 0 {
            StatusItemBeaconGlyph.image(count: count).draw(in: glyphRect)
        }
        if let conflict {
            StatusItemConflictGlyph.image(conflict).draw(in: glyphRect)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// The one-shot swell of the bullet after a capture lands.
enum StatusItemPulse {
    /// Total pulse length.
    static let duration: Duration = .milliseconds(420)
    /// Frames in one pulse.
    static let frameCount = 24
    /// Bullet radius at the swell peak, leaving a 1.1pt gap to the counter.
    static let peakBulletRadius: CGFloat = 2.9
    /// Interval between frames: `duration / frameCount` (17.5 ms).
    static let frameInterval: Duration = .nanoseconds(17_500_000)

    /// Radius at progress `t` in [0, 1]: `1.6 + 1.3 * sin(pi * t)`.
    static func bulletRadius(atProgress progress: Double) -> CGFloat {
        let clamped = min(max(progress, 0), 1)
        guard clamped > 0, clamped < 1 else {
            return StatusItemGlyph.Metrics.bulletRadius
        }
        let hump = 1.3 * sin(Double.pi * clamped)
        return StatusItemGlyph.Metrics.bulletRadius + CGFloat(hump)
    }

    /// `frameCount + 1` samples; the first and last equal the resting radius.
    static var bulletRadii: [CGFloat] {
        (0...frameCount).map {
            bulletRadius(atProgress: Double($0) / Double(frameCount))
        }
    }
}

/// The strings and glyph state for one resolution of `bob` plus the wake
/// beacon, testable without a real `NSStatusItem`.
struct StatusItemPresentation: Equatable {
    let glyphState: StatusItemGlyph.State
    let toolTip: String
    let accessibilityLabel: String
    /// The conditional first menu row; nil while healthy.
    let issueMenuTitle: String?
    /// Unacknowledged delivered wake tasks. Zero hides the beacon.
    let snoozeCount: Int
    /// What sync set aside. Nil hides the red badge and its menu rows.
    let conflict: ConflictAlarm?
    /// The machines to draw beside the glyph. Empty keeps the square icon.
    let cells: [StatusItemCapacityCell]

    init(
        isBobResolved: Bool, snoozeCount: Int = 0, conflict: ConflictAlarm? = nil,
        capacity: [MachineCapacityRow] = []
    ) {
        self.conflict = conflict
        cells = capacity.map(StatusItemCapacityCell.init)
        let count = max(0, snoozeCount)
        self.snoozeCount = count
        if isBobResolved {
            glyphState = .ready
            issueMenuTitle = nil
        } else {
            glyphState = .bobUnresolved
            issueMenuTitle = "bob Not Resolved — Open Settings…"
        }
        var badges = [conflict?.summary].compactMap { $0 }
        if count > 0 {
            badges.append(count == 1 ? "1 snoozed task ready" : "\(count) snoozed tasks ready")
        }
        let beaconSuffix = badges.map { " — \($0)" }.joined()
        let beaconAccessibilitySuffix = badges.map { ", \($0)" }.joined()
        let machines = capacity.map { $0.spoken() }
        let machineLines = machines.map { "\n\($0)" }.joined()
        let machineSentences = machines.map { ". \($0)" }.joined()
        if isBobResolved {
            toolTip = "Bob Mac Capture\(beaconSuffix)\(machineLines)"
            accessibilityLabel =
                "Bob Mac Capture\(beaconAccessibilitySuffix)\(machineSentences)"
        } else {
            let baseTip = "Bob Mac Capture — bob is not resolved. Check Settings."
            let baseLabel = "Bob Mac Capture, bob not resolved"
            toolTip = "\(baseTip)\(beaconSuffix)\(machineLines)"
            accessibilityLabel = "\(baseLabel)\(beaconAccessibilitySuffix)\(machineSentences)"
        }
    }
}

/// The value handed to the renderer: everything above it stays testable without
/// a real `NSStatusItem`.
struct StatusItemFrame: Equatable {
    let glyphState: StatusItemGlyph.State
    let bulletRadius: CGFloat
    let toolTip: String
    let accessibilityLabel: String
    /// Unacknowledged delivered wake tasks rendered with the frame.
    let snoozeCount: Int
    let conflictBadge: StatusItemConflictBadge?
    var cells: [StatusItemCapacityCell] = []
}
