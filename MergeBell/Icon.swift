import AppKit

func strokeMergeRequest(in rect: NSRect, lineWidth: CGFloat) {
    let scale = rect.width / 24
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: rect.minX + x * scale, y: rect.maxY - y * scale)
    }
    func circle(_ x: CGFloat, _ y: CGFloat) -> NSRect {
        NSRect(x: rect.minX + (x - 2.3) * scale, y: rect.maxY - (y + 2.3) * scale, width: 4.6 * scale, height: 4.6 * scale)
    }

    let path = NSBezierPath()
    path.lineWidth = lineWidth * scale
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.appendOval(in: circle(6, 6))
    path.appendOval(in: circle(6, 18))
    path.appendOval(in: circle(18, 18))
    path.move(to: point(6, 8.3))
    path.line(to: point(6, 15.7))
    path.move(to: point(18, 15.7))
    path.appendArc(from: point(18, 7), to: point(15, 7), radius: 3 * scale)
    path.line(to: point(11, 7))
    path.move(to: point(13, 4.8))
    path.line(to: point(10.8, 7))
    path.line(to: point(13, 9.2))
    path.stroke()
}
