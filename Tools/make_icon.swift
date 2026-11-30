// Renders the MemoryCheck app icon at 1024x1024.
// Usage: swift Tools/make_icon.swift <output.png>
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((hex >> 16) & 0xff) / 255,
                                         CGFloat((hex >> 8) & 0xff) / 255,
                                         CGFloat(hex & 0xff) / 255, a])!
}
func grad(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}
func squircle(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// Apple icon grid: 824pt body inside 1024 canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = squircle(body, 186)

// --- Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0x000000, 0.45))
ctx.addPath(bodyPath); ctx.setFillColor(rgb(0x10162B)); ctx.fillPath()
ctx.restoreGState()

// --- Background
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0x2B3A78), rgb(0x161C44), rgb(0x0A0D22)], [0, 0.55, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// glow behind the chip
ctx.drawRadialGradient(grad([rgb(0x3FE0D0, 0.35), rgb(0x3FE0D0, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 500), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 500), endRadius: 430, options: [])
// subtle top sheen
ctx.drawRadialGradient(grad([rgb(0xFFFFFF, 0.16), rgb(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 980), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 980), endRadius: 560, options: [])
ctx.restoreGState()

// --- Chip pins
let chip = CGRect(x: 262, y: 262, width: 500, height: 500)
let pinCount = 7
let pinW: CGFloat = 30, pinL: CGFloat = 62
let pinGrad = grad([rgb(0xFFE7A3), rgb(0xE0A83A), rgb(0x9C6A12)], [0, 0.5, 1])
func drawPin(_ r: CGRect, vertical: Bool) {
    ctx.saveGState()
    ctx.addPath(squircle(r, 9)); ctx.clip()
    if vertical {
        ctx.drawLinearGradient(pinGrad, start: CGPoint(x: r.minX, y: r.midY), end: CGPoint(x: r.maxX, y: r.midY), options: [])
    } else {
        ctx.drawLinearGradient(pinGrad, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
    }
    ctx.restoreGState()
}
let span = chip.width - 120
for i in 0..<pinCount {
    let t = 60 + span * CGFloat(i) / CGFloat(pinCount - 1) - pinW / 2
    drawPin(CGRect(x: chip.minX + t, y: chip.maxY - 10, width: pinW, height: pinL), vertical: true)
    drawPin(CGRect(x: chip.minX + t, y: chip.minY - pinL + 10, width: pinW, height: pinL), vertical: true)
    drawPin(CGRect(x: chip.minX - pinL + 10, y: chip.minY + t, width: pinL, height: pinW), vertical: false)
    drawPin(CGRect(x: chip.maxX - 10, y: chip.minY + t, width: pinL, height: pinW), vertical: false)
}

// --- Chip body
let chipPath = squircle(chip, 70)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0x000000, 0.6))
ctx.addPath(chipPath); ctx.setFillColor(rgb(0x1A1F3A)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(chipPath); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0x3A4272), rgb(0x1C2142), rgb(0x0F1228)], [0, 0.5, 1]),
                       start: CGPoint(x: chip.minX, y: chip.maxY), end: CGPoint(x: chip.maxX, y: chip.minY), options: [])
ctx.restoreGState()
// bevel stroke
ctx.saveGState()
ctx.addPath(squircle(chip.insetBy(dx: 3, dy: 3), 67)); ctx.setLineWidth(6)
ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.35), rgb(0xFFFFFF, 0.02)], [0, 1]),
                       start: CGPoint(x: 512, y: chip.maxY), end: CGPoint(x: 512, y: chip.minY), options: [])
ctx.restoreGState()

// --- Gauge
let c = CGPoint(x: 512, y: 512)
let R: CGFloat = 165, lw: CGFloat = 46
let startA = CGFloat.pi * 1.25          // 225° (lower-left)
let sweep = CGFloat.pi * 1.5            // 270° total
let fill: CGFloat = 0.68

func arcPath(_ from: CGFloat, _ to: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.addArc(center: c, radius: R, startAngle: from, endAngle: to, clockwise: true)
    return p.copy(strokingWithWidth: lw, lineCap: .round, lineJoin: .round, miterLimit: 10)
}
// track
ctx.addPath(arcPath(startA, startA - sweep)); ctx.setFillColor(rgb(0x000000, 0.35)); ctx.fillPath()
ctx.addPath(arcPath(startA, startA - sweep)); ctx.setStrokeColor(rgb(0xFFFFFF, 0.06)); ctx.setLineWidth(2); ctx.strokePath()

// value arc with glow + angular-ish gradient (linear across the arc)
let valPath = arcPath(startA, startA - sweep * fill)
let arcGrad = grad([rgb(0x45F3B0), rgb(0x2FD6E8), rgb(0x5B8CFF)], [0, 0.5, 1])
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: rgb(0x3FF0D0, 0.9))
ctx.addPath(valPath); ctx.setFillColor(rgb(0x3FE0D0)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(valPath); ctx.clip()
ctx.drawLinearGradient(arcGrad, start: CGPoint(x: c.x - R, y: c.y - R), end: CGPoint(x: c.x + R, y: c.y + R * 0.4), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// highlight on the arc
ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.35), rgb(0xFFFFFF, 0)], [0, 1]),
                       start: CGPoint(x: 512, y: c.y + R + lw), end: CGPoint(x: 512, y: c.y), options: [])
ctx.restoreGState()

// tick marks inside the gauge
ctx.saveGState()
ctx.setLineCap(.round)
for i in 0...10 {
    let a = startA - sweep * CGFloat(i) / 10
    let r1 = R - lw / 2 - 22, r2 = R - lw / 2 - (i % 5 == 0 ? 50 : 36)
    ctx.move(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
    ctx.addLine(to: CGPoint(x: c.x + cos(a) * r2, y: c.y + sin(a) * r2))
    ctx.setStrokeColor(rgb(0xFFFFFF, i % 5 == 0 ? 0.55 : 0.28))
    ctx.setLineWidth(i % 5 == 0 ? 9 : 6)
    ctx.strokePath()
}
ctx.restoreGState()

// center hub: three memory "bars" (free memory blocks)
let barW: CGFloat = 26, gap: CGFloat = 16
let heights: [CGFloat] = [70, 110, 150]
let baseY: CGFloat = 440
let totalW = barW * 3 + gap * 2
for (i, h) in heights.enumerated() {
    let r = CGRect(x: 512 - totalW / 2 + CGFloat(i) * (barW + gap), y: baseY, width: barW, height: h)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: rgb(0x45F3B0, 0.7))
    ctx.addPath(squircle(r, 9)); ctx.setFillColor(rgb(0x45F3B0)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(squircle(r, 9)); ctx.clip()
    ctx.drawLinearGradient(grad([rgb(0xE8FFF6), rgb(0x45F3B0), rgb(0x1BB4A0)], [0, 0.4, 1]),
                           start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
    ctx.restoreGState()
}

// --- Body edge highlight
ctx.saveGState()
ctx.addPath(squircle(body.insetBy(dx: 1.5, dy: 1.5), 185)); ctx.setLineWidth(3)
ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.drawLinearGradient(grad([rgb(0xFFFFFF, 0.30), rgb(0xFFFFFF, 0.03)], [0, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
