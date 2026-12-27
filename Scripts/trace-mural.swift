// swiftc -O Scripts/trace-mural.swift -o /tmp/trace-mural
// /tmp/trace-mural source.png mural.svg
import Foundation
import CoreGraphics
import ImageIO
import simd

private typealias Point = SIMD2<Float>

private struct Mural {
    static let width = 1280, height = 528, shades = 24
    static let stride = width + 2
    let field: [Float]
    let palette: [Int]

    init(_ file: URL) throws {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw Failure("Cannot decode \(file.path)")
        }
        let w = Self.width, h = Self.height, row = Self.stride
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: rgb, bitmapInfo: format),
              let buffer = context.data else { throw Failure("Cannot allocate the drawing surface") }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let scale = max(CGFloat(w) / CGFloat(image.width), CGFloat(h) / CGFloat(image.height))
        let dx = CGFloat(image.width) * scale, dy = CGFloat(image.height) * scale
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (CGFloat(w)-dx)/2, y: (CGFloat(h)-dy)/2, width: dx, height: dy))

        // Slightly soften subpixel grain. Keep enough local contrast to
        // trace eyes and the edges of faces in the shallow relief.
        var grey = [Float](repeating: 0, count: w*h)
        withExtendedLifetime(context) {
            let data = buffer.assumingMemoryBound(to: UInt8.self)
            for i in grey.indices {
                let r = Float(data[i*4]), g = Float(data[i*4+1]), b = Float(data[i*4+2])
                grey[i] = 0.2126*r + 0.7152*g + 0.0722*b
            }
        }
        var horizontal = grey
        for y in 0..<h {
            for x in 1..<(w-1) {
                let i = x + y*w
                horizontal[i] = grey[i]*0.56 + (grey[i-1] + grey[i+1])*0.22
            }
        }
        // Outside samples close contours at the rim of the crop.
        var samples = [Float](repeating: -1, count: row*(h+2))
        var histogram = [Int](repeating: 0, count: 256)
        for y in 0..<h {
            for x in 0..<w {
                let i = x + y*w
                let pair = horizontal[max(0,y-1)*w+x] + horizontal[min(y+1,h-1)*w+x]
                let value = horizontal[i]*0.56 + pair*0.22
                samples[(y+1)*row+x+1] = value
                histogram[Int(value.rounded())] += 1
            }
        }
        field = samples
        // Adapt the levels to the photograph without changing its tonality.
        func percentile(_ rank: Int) -> Int {
            var sum = 0
            for i in histogram.indices {
                sum += histogram[i]
                if sum > rank { return i }
            }
            return 255
        }
        let low = percentile(w*h/5000), high = percentile(w*h-1-w*h/5000)
        let steps = min(Self.shades-1, high-low)
        var levels = [low]
        if steps > 0 {
            for i in 1...steps { levels.append(low + ((high-low)*i + steps/2)/steps) }
        }
        palette = levels
    }

    // Each lattice edge has one stable index. Adjacent cells point to the
    // same interpolated vertex, so no coordinate welding is required.
    func vertex(_ edge: Int, _ level: Float) -> Point {
        let i = edge >> 1, row = Self.stride
        let x = Float(i % row) - 0.5, y = Float(i / row) - 0.5
        let horizontal = edge & 1 == 0
        let a = field[i], b = field[i + (horizontal ? 1 : row)]
        let fraction: Float = a < 0 || b < 0 ? 0.5 : (level-a)/(b-a)
        return horizontal ? [x+fraction,y] : [x,y+fraction]
    }

    func connect(_ level: Float, _ next: inout [Int32]) {
        let row = Self.stride
        for y in 0...Self.height {
            for x in 0...Self.width {
                let i = y*row+x
                let a = field[i], b = field[i+1], c = field[i+row+1], d = field[i+row]
                var code = a >= level ? 1 : 0
                if b >= level { code |= 2 }
                if c >= level { code |= 4 }
                if d >= level { code |= 8 }
                if code == 0 || code == 15 { continue }
                let top = 2*i, right = top+3, bottom = top+2*row, left = top+1
                switch code {
                case 1: next[top] = Int32(left)
                case 2: next[right] = Int32(top)
                case 3: next[right] = Int32(left)
                case 4: next[bottom] = Int32(right)
                case 6: next[bottom] = Int32(top)
                case 7: next[bottom] = Int32(left)
                case 8: next[left] = Int32(bottom)
                case 9: next[top] = Int32(bottom)
                case 11: next[right] = Int32(bottom)
                case 12: next[left] = Int32(right)
                case 13: next[top] = Int32(right)
                case 14: next[left] = Int32(top)
                default:
                    // Use the bilinear saddle to resolve diagonal corners.
                    let diagonal = (a-level)*(c-level) > (b-level)*(d-level)
                    if code == 5 {
                        next[top] = Int32(diagonal ? right : left)
                        next[bottom] = Int32(diagonal ? left : right)
                    } else {
                        next[left] = Int32(diagonal ? bottom : top)
                        next[right] = Int32(diagonal ? top : bottom)
                    }
                }
            }
        }
    }

    func write(to output: URL) throws {
        let w = Self.width, h = Self.height
        var svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="\(w)" height="\(h)" viewBox="0 0 \(w) \(h)">
        <g transform="scale(0.125)" fill-rule="evenodd">

        """
        func fill(_ shade: Int) -> String { String(format: "#%06x", shade*0x010101) }
        svg += "<path fill=\"\(fill(palette[0]))\" d=\"M0 0H\(8*w)V\(8*h)H0Z\"/>\n"
        var next = [Int32](repeating: -1, count: 2*field.count)
        var path = [Point](), contours = 0
        for (low,high) in zip(palette,palette.dropFirst()) {
            let level = Float(low+high)/2
            connect(level, &next)
            var d = ""
            for start in next.indices where next[start] >= 0 {
                var edge = start
                path.removeAll(keepingCapacity: true)
                repeat {
                    guard edge >= 0 else { throw Failure("Unclosed contour at shade \(high)") }
                    path.append(vertex(edge,level))
                    let successor = next[edge]
                    next[edge] = -1
                    edge = Int(successor)
                } while edge != start
                if appendContour(path, to: &d) { contours += 1 }
            }
            if !d.isEmpty { svg += "<path fill=\"\(fill(high))\" d=\"\(d)\"/>\n" }
        }
        svg += "</g>\n</svg>\n"
        let bytes = Data(svg.utf8)
        try bytes.write(to: output, options: .atomic)
        print("\(output.lastPathComponent)  \(w)×\(h)  \(palette.count) shades  \(contours) contours  \(bytes.count) bytes")
    }
}

// Split the closed ring at its farthest point before iterative RDP.
// Relative coordinates use eighths of a pixel for compact path data.
private func appendContour(_ points: [Point], to output: inout String) -> Bool {
    let n = points.count
    guard n >= 4 else { return false }
    var farthest: Float = 0, split = 0, twiceArea: Float = 0
    let anchor = points[0]
    var last = Point.zero
    for i in 1..<n {
        let delta = points[i] - anchor
        twiceArea += last.x*delta.y - last.y*delta.x
        let d = length_squared(delta)
        if d > farthest { farthest = d; split = i }
        last = delta
    }
    guard abs(twiceArea) >= 2.6, split > 0 else { return false }
    var keep = [Bool](repeating: false, count: n)
    keep[0] = true
    keep[split] = true
    var spans = [(0,split),(split,n)]
    while let (a,b) = spans.popLast() {
        let start = points[a], v = points[b % n] - start
        let scale = 1 / max(0.000001,length_squared(v))
        var largest: Float = 0.46*0.46, cut = -1
        for i in (a+1)..<b {
            let u = points[i] - start
            let error = length_squared(u - v*max(0,min(1,dot(u,v)*scale)))
            if error > largest { largest = error; cut = i }
        }
        if cut >= 0 {
            keep[cut] = true
            spans.append((a,cut))
            spans.append((cut,b))
        }
    }
    var previous = SIMD2<Int>.zero, count = 0
    let offset = output.endIndex
    for i in 0..<n where keep[i] {
        let q = SIMD2<Int>((points[i]*8).rounded(.toNearestOrAwayFromZero))
        let delta = q &- previous
        if count == 0 { output += "M\(q.x) \(q.y)" }
        else {
            if delta == .zero { continue }
            output += count == 1 ? "l" : " "
            output += "\(delta.x) \(delta.y)"
        }
        count += 1
        previous = q
    }
    guard count >= 3 else { output.removeSubrange(offset...); return false }
    output += "Z"
    return true
}

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

do {
    let args = CommandLine.arguments
    guard args.count == 3 else { throw Failure("Usage: trace-mural input.png output.svg") }
    let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[2])
    guard input.standardizedFileURL != output.standardizedFileURL else {
        throw Failure("Choose a separate path for the SVG output")
    }
    try Mural(input).write(to: output)
} catch {
    FileHandle.standardError.write(Data("trace-mural: \(error)\n".utf8))
    exit(1)
}
