import AppKit

func ink(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
  NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
func point(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
  let rad = angle * .pi / 180
  return CGPoint(x: 512 + radius * cos(rad), y: 456 + radius * sin(rad))
}
func stroke(_ path: NSBezierPath, _ width: CGFloat, _ color: NSColor) {
  path.lineWidth = width
  path.lineCapStyle = .round
  path.lineJoinStyle = .round
  color.setStroke()
  path.stroke()
}
func segment(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ c: NSColor) {
  let p = NSBezierPath()
  p.move(to: a)
  p.line(to: b)
  stroke(p, width, c)
}

for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let px = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let shape = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
      xRadius: 186, yRadius: 186)
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -16), blur: 28, color: ink(2, 9, 25, 0.24).cgColor)
    ink(11, 27, 50).setFill()
    shape.fill()
    cg.restoreGState()
    NSGradient(colors: [ink(7, 18, 45), ink(12, 50, 79), ink(25, 99, 122)])!.draw(
      in: shape, angle: 64)
    stroke(shape, 5, ink(191, 240, 255, 0.28))
    let colors = [ink(68, 166, 255), ink(63, 214, 247), ink(99, 248, 222), ink(213, 254, 186)]
    for i in 0..<4 {
      let arc = NSBezierPath()
      let start = 187 - CGFloat(i) * 51
      arc.appendArc(
        withCenter: CGPoint(x: 512, y: 456), radius: 264,
        startAngle: start, endAngle: start - 37, clockwise: true)
      stroke(arc, px >= 64 ? 46 : 54, colors[i])
    }
    if px > 32 {
      for angle in stride(from: CGFloat(180), through: 0, by: -22.5) {
        segment(point(angle, 190), point(angle, 206), 9, ink(220, 247, 255, 0.5))
      }
    }
    let needle = NSBezierPath()
    needle.move(to: point(124, 36))
    needle.line(to: point(34, 227))
    needle.line(to: point(-56, 36))
    needle.close()
    ink(243, 253, 255).setFill()
    needle.fill()
    let hub = NSBezierPath(ovalIn: NSRect(x: 458, y: 402, width: 108, height: 108))
    hub.fill()
    let wave = NSBezierPath()
    wave.move(to: CGPoint(x: 281, y: 302))
    wave.curve(
      to: CGPoint(x: 512, y: 299), controlPoint1: CGPoint(x: 366, y: 351),
      controlPoint2: CGPoint(x: 421, y: 334))
    wave.curve(
      to: CGPoint(x: 743, y: 303), controlPoint1: CGPoint(x: 604, y: 263),
      controlPoint2: CGPoint(x: 658, y: 254))
    stroke(wave, px >= 64 ? 35 : 45, ink(120, 239, 230))
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 2 ? "@2x" : ""
    let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(
      "icon_\(size)x\(size)\(suffix).png")
    try rep.representation(using: .png, properties: [:])!.write(to: url)
  }
}
