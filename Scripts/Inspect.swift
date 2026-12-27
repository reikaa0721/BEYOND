import Foundation
import ImageIO
import CoreGraphics

// Compare only the middle 50% of height, excluding menus and the home indicator.
func sample(_ path: String) -> [Double] {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let src = CGImageSourceCreateWithURL(url, nil),
          let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fatalError(path) }
    var data = [UInt8](repeating: 0, count: 64*128*4)
    data.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: 64, height: 128, bitsPerComponent: 8,
                            bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 128))
    }
    let rgb = (32*256..<96*256).filter { $0 % 4 != 3 }.map { Double(data[$0]) }
    let mean = rgb.reduce(0,+) / Double(rgb.count)
    let sd = sqrt(rgb.map { ($0-mean)*($0-mean) }.reduce(0,+) / Double(rgb.count))
    print(path, image.width, image.height, "mean", mean, "SD", sd)
    if sd <= 4 || mean <= 2 || mean >= 250 {
        print("Black, white or flat capture")
        exit(2)
    }
    return rgb
}

func distance(_ a: [Double], _ b: [Double]) -> Double {
    zip(a,b).map { abs($0 - $1) }.reduce(0,+) / Double(a.count)
}
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--ready" {
    _ = sample(CommandLine.arguments[2])
    exit(0)
}
precondition(CommandLine.arguments.count >= 3, "Need at least two distinct scenes")
var seen = [[Double]]()
for path in CommandLine.arguments.dropFirst() {
    let frame = sample(path + ".png")
    let delta = distance(frame, sample(path + "-repeat.png"))
    print("Fixed scene MAE", delta)
    precondition(delta < 3, "Fixed camera instability")
    for other in seen { precondition(distance(frame,other) > 6, "No scene change") }
    seen.append(frame)
}
