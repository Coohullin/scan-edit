// Draws the Film Scan Fixer app icon: a retro 35mm film canister, front view. Writes a 1024px PNG.
// Build: swiftc -sdk <MacOSX15.5.sdk> draw.swift -o drawicon && ./drawicon out.png
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)   // y down
let ns = NSGraphicsContext(cgContext: ctx, flipped: true)

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
  CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func nc(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor { NSColor(cgColor: c(hex, a))! }
func grad(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
  CGGradient(colorsSpace: cs, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}
func fillH(_ p: CGPath, _ x0: CGFloat, _ x1: CGFloat, _ stops: [(CGFloat, CGColor)]) {
  ctx.saveGState(); ctx.addPath(p); ctx.clip()
  ctx.drawLinearGradient(grad(stops), start: CGPoint(x: x0, y: 0), end: CGPoint(x: x1, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  ctx.restoreGState()
}
func fillV(_ p: CGPath, _ y0: CGFloat, _ y1: CGFloat, _ stops: [(CGFloat, CGColor)]) {
  ctx.saveGState(); ctx.addPath(p); ctx.clip()
  ctx.drawLinearGradient(grad(stops), start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  ctx.restoreGState()
}
func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath { CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil) }
// Text rotated 90° anticlockwise (reads bottom to top), centred on (cx, cy)
func vtext(_ s: String, _ font: NSFont, _ color: NSColor, _ cx: CGFloat, _ cy: CGFloat, kern: CGFloat = 0, stroke: (NSColor, CGFloat)? = nil) {
  var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: kern]
  let str = NSAttributedString(string: s, attributes: a)
  let sz = str.size()
  NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ns
  ctx.saveGState(); ctx.translateBy(x: cx, y: cy); ctx.rotate(by: -.pi / 2)
  if let (sc, w) = stroke {   // outline drawn underneath the fill
    a[.strokeColor] = sc; a[.strokeWidth] = w
    NSAttributedString(string: s, attributes: a).draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
  }
  str.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
  ctx.restoreGState(); NSGraphicsContext.restoreGraphicsState()
}

// Palette: faded 70s print colours
let cream: UInt32 = 0xefe4cc, mustard: UInt32 = 0xe2a632, ink: UInt32 = 0x1e1a17, rust: UInt32 = 0x7a4a3a, offWhite: UInt32 = 0xf6eedc

// Tile
let tilePath = rr(100, 100, 824, 824, 186)
ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: c(0, 0.28))
ctx.addPath(tilePath); ctx.setFillColor(c(cream)); ctx.fillPath(); ctx.restoreGState()
fillV(tilePath, 100, 924, [(0, c(0xf3eada)), (1, c(0xe4d6b9))])

let x0: CGFloat = 322, x1: CGFloat = 632          // label / body
let top: CGFloat = 300, bot: CGFloat = 800
let capX0 = x0 - 10, capX1 = x1 + 10, capH: CGFloat = 36

// Floor shadow
ctx.saveGState(); ctx.addPath(tilePath); ctx.clip()
ctx.setShadow(offset: .zero, blur: 40, color: c(0x4a3820, 0.45))
ctx.addPath(CGPath(ellipseIn: CGRect(x: capX0 + 10, y: bot - 6, width: 440, height: 34), transform: nil)); ctx.setFillColor(c(0x4a3820, 0.14)); ctx.fillPath()
ctx.restoreGState()

// Film leader on the right, behind the body: rusty brown base with two perforations near the top
let lx0 = x1 - 20, lx1: CGFloat = 752, ly0: CGFloat = 392, ly1: CGFloat = 650
let leader = CGMutablePath()
leader.move(to: CGPoint(x: lx0, y: ly0)); leader.addLine(to: CGPoint(x: lx1 - 34, y: ly0))
leader.addQuadCurve(to: CGPoint(x: lx1, y: ly0 + 34), control: CGPoint(x: lx1, y: ly0))
leader.addLine(to: CGPoint(x: lx1, y: ly1)); leader.addLine(to: CGPoint(x: lx0, y: ly1)); leader.closeSubpath()
ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 4, height: 8), blur: 14, color: c(0x3a2414, 0.3))
ctx.addPath(leader); ctx.setFillColor(c(rust)); ctx.fillPath(); ctx.restoreGState()
fillH(leader, lx0, lx1, [(0, c(0x5e382b)), (0.35, c(0x86523f)), (1, c(0x6e4233))])
for hx in [CGFloat(668), 708] { ctx.addPath(rr(hx, ly0 + 26, 24, 34, 7)) }
ctx.setFillColor(c(offWhite)); ctx.fillPath()

// Label body
let body = CGPath(rect: CGRect(x: x0, y: top, width: x1 - x0, height: bot - top), transform: nil)
ctx.addPath(body); ctx.setFillColor(c(mustard)); ctx.fillPath()
// Stripe panel: fine black pinstripes on the right
let sx0: CGFloat = 512, sx1: CGFloat = 610
ctx.saveGState(); ctx.clip(to: CGRect(x: sx0, y: top, width: sx1 - sx0, height: bot - top))
var sx = sx0
while sx < sx1 { ctx.setFillColor(c(ink)); ctx.fill(CGRect(x: sx, y: top, width: 6, height: bot - top)); sx += 13 }
ctx.restoreGState()
// Big number over the stripes, cream with an ink outline
let big = NSFont(name: "Futura-CondensedExtraBold", size: 150) ?? NSFont.systemFont(ofSize: 150, weight: .black)
vtext("35", big, nc(offWhite), (sx0 + sx1) / 2 + 4, 545, kern: 2, stroke: (nc(ink), 9))
// Thin product line down the right edge
let sm = NSFont(name: "Futura-Bold", size: 30) ?? NSFont.boldSystemFont(ofSize: 30)
// Left column: two lines of type, like the old boxes
let mid = NSFont(name: "Futura-Medium", size: 50) ?? NSFont.systemFont(ofSize: 50, weight: .medium)
vtext("35mm Film", mid, nc(ink), 398, 545)
vtext("for Fixing", mid, nc(ink), 454, 545)
let tiny = NSFont(name: "Futura-Medium", size: 17) ?? NSFont.systemFont(ofSize: 17)
vtext("FSF 100 • 36", tiny, nc(ink, 0.75), 350, 680, kern: 1.5)

// Cylinder shading over the label
ctx.saveGState(); ctx.addPath(body); ctx.clip()
ctx.drawLinearGradient(grad([(0, c(0x000000, 0.34)), (0.1, c(0x000000, 0.12)), (0.3, c(0xffffff, 0.16)), (0.42, c(0xffffff, 0.05)), (0.72, c(0x000000, 0.06)), (1, c(0x000000, 0.4))]),
  start: CGPoint(x: x0, y: 0), end: CGPoint(x: x1, y: 0), options: [])
ctx.restoreGState()

// Caps: soft black, rounded, with a sheen
let capShade: [(CGFloat, CGColor)] = [(0, c(0x0f0d0c)), (0.28, c(0x3b3632)), (0.4, c(0x2a2623)), (1, c(0x0c0b0a))]
let capT = rr(capX0, top - capH + 6, capX1 - capX0, capH, 10), capB = rr(capX0, bot - 6, capX1 - capX0, capH, 10)
fillH(capT, capX0, capX1, capShade); fillH(capB, capX0, capX1, capShade)
// Spool stub
let stub = rr(428, top - capH - 52, 104, 60, 10)
fillH(stub, 428, 532, capShade)
ctx.setFillColor(c(0xffffff, 0.08)); ctx.fill(CGRect(x: 428, y: top - capH - 46, width: 104, height: 4))

let img = ctx.makeImage()!
try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
