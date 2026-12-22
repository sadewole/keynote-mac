import AppKit

/// Custom vector-drawn monochrome template logo for the macOS menu bar (`NSStatusItem`):
/// a sculpted mechanical keycap with radiating acoustic sound waves.
@MainActor
enum KeynoteLogo {
    static func statusBarImage(isActive: Bool) -> NSImage {
        let size = NSSize(width: 19, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            // Outer mechanical keycap skirt (subtle 3D tapered profile)
            let outer = NSBezierPath()
            outer.move(to: NSPoint(x: 3.2, y: 2.2))
            outer.line(to: NSPoint(x: 11.8, y: 2.2))
            outer.curve(
                to: NSPoint(x: 13.6, y: 4.1),
                controlPoint1: NSPoint(x: 13.0, y: 2.2),
                controlPoint2: NSPoint(x: 13.6, y: 2.9)
            )
            outer.line(to: NSPoint(x: 12.7, y: 11.4))
            outer.curve(
                to: NSPoint(x: 10.9, y: 13.1),
                controlPoint1: NSPoint(x: 12.5, y: 12.5),
                controlPoint2: NSPoint(x: 11.9, y: 13.1)
            )
            outer.line(to: NSPoint(x: 4.1, y: 13.1))
            outer.curve(
                to: NSPoint(x: 2.3, y: 11.4),
                controlPoint1: NSPoint(x: 3.1, y: 13.1),
                controlPoint2: NSPoint(x: 2.5, y: 12.5)
            )
            outer.line(to: NSPoint(x: 1.4, y: 4.1))
            outer.curve(
                to: NSPoint(x: 3.2, y: 2.2),
                controlPoint1: NSPoint(x: 1.4, y: 2.9),
                controlPoint2: NSPoint(x: 2.0, y: 2.2)
            )
            outer.close()

            // Inner sculpted keycap top face
            let capFace = NSBezierPath(
                roundedRect: NSRect(x: 3.7, y: 5.5, width: 7.6, height: 6.1),
                xRadius: 1.6,
                yRadius: 1.6
            )

            if isActive {
                // Solid keycap silhouette with cut-out sculpted top face for crisp contrast
                let combined = NSBezierPath()
                combined.append(outer)
                combined.append(capFace)
                combined.windingRule = .evenOdd
                combined.fill()

                // Small centered tactile home-row homing bar on the keycap face
                let homingBar = NSBezierPath(
                    roundedRect: NSRect(x: 6.1, y: 7.3, width: 2.8, height: 1.25),
                    xRadius: 0.6,
                    yRadius: 0.6
                )
                homingBar.fill()

                // Two crisp radiating acoustic sound wave arcs from upper-right
                let waveCenter = NSPoint(x: 11.8, y: 10.6)

                let innerWave = NSBezierPath()
                innerWave.appendArc(
                    withCenter: waveCenter,
                    radius: 3.3,
                    startAngle: -16,
                    endAngle: 76,
                    clockwise: false
                )
                innerWave.lineWidth = 1.45
                innerWave.lineCapStyle = .round
                innerWave.stroke()

                let outerWave = NSBezierPath()
                outerWave.appendArc(
                    withCenter: waveCenter,
                    radius: 5.7,
                    startAngle: -20,
                    endAngle: 80,
                    clockwise: false
                )
                outerWave.lineWidth = 1.45
                outerWave.lineCapStyle = .round
                outerWave.stroke()
            } else {
                // Muted / paused state: clean outlined keycap without sound waves
                outer.lineWidth = 1.35
                outer.lineJoinStyle = .round
                outer.stroke()

                capFace.lineWidth = 1.1
                capFace.stroke()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
