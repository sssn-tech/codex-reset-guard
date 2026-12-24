import SwiftUI

/// A solid edge travels left to right on activation and reverses on stop.
struct StatusWipe: Shape {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func path(in rect: CGRect) -> Path {
        guard progress > 0 else { return Path() }
        guard progress < 1 else { return Path(rect) }
        // Keep the edge 11° from vertical, with its top leading on activation.
        // Overscan both ends so the corners clear even on taller quota cards.
        let lead = rect.height * tan(CGFloat.pi * 11 / 180)
        let top = rect.minX + (rect.width + lead) * progress
        var path = Path()
        path.move(to: CGPoint(x:rect.minX - lead, y:rect.minY))
        path.addLine(to: CGPoint(x:top, y:rect.minY))
        path.addLine(to: CGPoint(x:top - lead, y:rect.maxY))
        path.addLine(to: CGPoint(x:rect.minX - lead, y:rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct Beacon: View {
    let active: Bool
    let warning: Bool
    var body: some View {
        Image(systemName:warning ? "exclamationmark.shield" : active ? "checkmark.shield.fill" : "shield")
            .font(.system(size:35,weight:.medium))
            .foregroundStyle(warning ? Color.orange : active ? Color.mint : .white.opacity(0.92))
            .contentTransition(.opacity)
            .frame(width:48,height:56).accessibilityHidden(true)
    }
}
