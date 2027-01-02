// Puts the recorded window on a backdrop, with the keys that were pressed below it.
// usage: compose WIDTH HEIGHT FPS STARTED EVENTS < raw BGRA frames > raw BGRA frames of 1920x1290
//
// EVENTS has a line for each event: the time in seconds, then `key NAME` or `say TEXT`. STARTED is the
// time of the first frame, by the same clock.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 6, let width = Int(arguments[1]), let height = Int(arguments[2]),
      let fps = Double(arguments[3]), let started = Double(arguments[4]) else {
    FileHandle.standardError.write(Data("usage: compose WIDTH HEIGHT FPS STARTED EVENTS\n".utf8))
    exit(2)
}

/// A key, and each time it was pressed without another in between.
struct Presses { var key: String; var times: [Double] }
struct Step { var text: String; var at: Double; var presses: [Presses] = [] }

var steps: [Step] = []
for line in try String(contentsOfFile: arguments[5], encoding: .utf8).split(separator: "\n") {
    let words = line.split(separator: " ", maxSplits: 2).map(String.init)
    guard words.count == 3, let time = Double(words[0]) else { continue }
    let at = time - started
    if words[1] == "say" { steps.append(Step(text: words[2], at: at)) }
    guard words[1] == "key", var step = steps.popLast() else { continue }
    if step.presses.last?.key == words[2] {
        step.presses[step.presses.count - 1].times.append(at)
    } else {
        step.presses.append(Presses(key: words[2], times: [at]))
    }
    steps.append(step)
}

let canvas = CGSize(width: 1280, height: 860)
/// Pixels for each unit of the canvas.
let density = 1.5
let scale = 1160 / Double(width)
let frame = CGRect(x: 60, y: 104, width: 1160, height: Double(height) * scale)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}

func context() -> CGContext {
    let width = Int(canvas.width * density), height = Int(canvas.height * density)
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.scaleBy(x: density, y: density)
    return c
}

let window = CGPath(roundedRect: frame, cornerWidth: 20, cornerHeight: 20, transform: nil)
let backdrop: CGImage = {
    let c = context()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0xff5d8f).cgColor, color(0x9b4dff).cgColor, color(0x2b6cff).cgColor] as CFArray, locations: [0, 0.55, 1])!
    c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas.height), end: CGPoint(x: canvas.width, y: 0), options: [])
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 44, color: color(0x10002a, 0.65).cgColor)
    c.addPath(window)
    c.setFillColor(color(0x0b0a10).cgColor)
    c.fillPath()
    return c.makeImage()!
}()

func text(_ string: String, _ size: Double, _ weight: NSFont.Weight, _ ink: NSColor) -> NSAttributedString {
    NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: ink])
}

func drawKeys(_ step: Step, at now: Double) {
    func count(_ times: Int) -> NSAttributedString { text("×\(times)", 20, .bold, color(0xffffff, 0.85)) }
    let caption = text(step.text, 26, .semibold, .white)
    let caps = step.presses.map { text($0.key, 24, .bold, color(0x2a1548)) }
    let capWidths = caps.map { max(46, $0.size().width + 28) }
    // There is room for every key of the step from its start, so that the caption stays in place.
    let widths = zip(capWidths, step.presses).map { $0 + ($1.times.count > 1 ? count($1.times.count).size().width + 8 : 0) + 12 }
    var x = (canvas.width - widths.reduce(0, +) - 8 - caption.size().width) / 2
    caption.draw(at: NSPoint(x: x, y: 54 - caption.size().height / 2))
    x += caption.size().width + 20
    for (i, cap) in caps.enumerated() {
        defer { x += widths[i] }
        let times = step.presses[i].times.filter { $0 <= now }
        guard let last = times.last else { continue }
        let down = now - last < 0.08 ? 3.0 : 0
        let key = NSRect(x: x, y: 32 - down, width: capWidths[i], height: 44)
        color(0x2a1548, 0.55).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 27, width: capWidths[i], height: 46), xRadius: 11, yRadius: 11).fill()
        (down > 0 ? color(0xffe27a) : .white).setFill()
        NSBezierPath(roundedRect: key, xRadius: 11, yRadius: 11).fill()
        cap.draw(at: NSPoint(x: key.midX - cap.size().width / 2, y: key.midY - cap.size().height / 2))
        if times.count > 1 {
            let label = count(times.count)
            label.draw(at: NSPoint(x: key.maxX + 7, y: 54 - label.size().height / 2))
        }
    }
}

let size = width * height * 4
var number = 0
while let raw = try FileHandle.standardInput.read(upToCount: size) {
    var data = raw
    while data.count < size, let more = try FileHandle.standardInput.read(upToCount: size - data.count) { data.append(more) }
    guard data.count == size else { break }
    autoreleasepool {
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                            bitmapInfo: [CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue), .byteOrder32Little],
                            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        let c = context()
        c.draw(backdrop, in: CGRect(origin: .zero, size: canvas))
        c.saveGState()
        c.addPath(window)
        c.clip()
        c.interpolationQuality = .high
        c.draw(image, in: frame)
        c.restoreGState()
        c.addPath(window)
        c.setStrokeColor(color(0xffffff, 0.22).cgColor)
        c.strokePath()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let now = Double(number) / fps
        if let step = steps.last(where: { $0.at <= now }) { drawKeys(step, at: now) }
        try! FileHandle.standardOutput.write(contentsOf: Data(bytesNoCopy: c.data!, count: c.bytesPerRow * c.height, deallocator: .none))
    }
    number += 1
}
