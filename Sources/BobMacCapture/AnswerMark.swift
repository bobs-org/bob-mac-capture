import SwiftUI

/// The A that leads a task's answer row. Bob's Obsidian plugin and the task
/// block share this one drawing in place of the row's bullet and emoji.
struct AnswerMark: View {
    var size: CGFloat = 13

    var body: some View {
        let inkSize = size * 0.92
        AnswerMarkShape()
            .stroke(
                style: StrokeStyle(
                    lineWidth: inkSize * 1.75 / 16, lineCap: .round, lineJoin: .round)
            )
            .frame(width: inkSize, height: inkSize)
            .frame(width: size, height: size)
            .accessibilityLabel("Answer")
    }
}

/// Normalized 16×16 geometry shared with Bob's Obsidian answer mask.
struct AnswerMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x / 16, y: rect.minY + rect.height * y / 16)
        }
        var path = Path()
        path.move(to: point(3.5, 13))
        path.addLine(to: point(8, 3))
        path.addLine(to: point(12.5, 13))
        path.move(to: point(5.1, 9.5))
        path.addLine(to: point(10.9, 9.5))
        return path
    }
}
