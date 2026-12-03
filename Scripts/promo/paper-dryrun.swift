// Recognition dry run for the AI spot's Receipts & documents seed (promo/ai-spot/capture-spec.md).
// Runs Apple's own Vision requests on the runner, the way the live app (0b5702c) reads a photo:
//   - a 360-point aspect-fit copy (PhotoInsights.swift `picture`)
//   - VNClassifyImageRequest, labels kept at hasMinimumRecall(0.01, forPrecision: 0.9)
//   - VNDetectFaceRectanglesRequest (any face keeps a photo out of the group)
//   - sharpness (128-px grey Laplacian variance) and brightness (32-px grey mean), because the blurry
//     (< 40), dark (< 14) and accidental groups take a photo before Receipts & documents does.
// A file "lands" when it carries receipt / document / printed_page / checkbook, has no face, and is
// neither blurry nor dark (FreeUpGroups.swift). The date rule (over 90 days) is set by the seed.
// Prints one tab-separated line per file: verdict, file, labels, faces, sharpness, brightness.
//
//   swift Scripts/promo/paper-dryrun.swift <file> [<file> ...]
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Vision

let paper: Set<String> = ["receipt", "document", "printed_page", "checkbook"]

func small(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 360]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

func grey(_ image: CGImage, _ side: Int) -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: side * side)
    if let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return pixels
}

func brightness(_ image: CGImage) -> Double {
    let pixels = grey(image, 32)
    return Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count)
}

func sharpness(_ image: CGImage) -> Double {
    let side = 128
    let pixels = grey(image, side)
    var sum = 0.0, squares = 0.0, count = 0.0
    for y in 1..<(side - 1) {
        for x in 1..<(side - 1) {
            let at = y * side + x
            let value = Double(4 * Int(pixels[at]) - Int(pixels[at - 1]) - Int(pixels[at + 1]) - Int(pixels[at - side]) - Int(pixels[at + side]))
            sum += value
            squares += value * value
            count += 1
        }
    }
    let mean = sum / count
    return squares / count - mean * mean
}

for path in CommandLine.arguments.dropFirst() {
    guard let picture = small(path) else {
        print("unreadable\t\(path)")
        continue
    }
    let classify = VNClassifyImageRequest()
    let faces = VNDetectFaceRectanglesRequest()
    try? VNImageRequestHandler(cgImage: picture).perform([classify, faces])
    let kept = (classify.results ?? []).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }
    let labels = kept.map(\.identifier).sorted()
    let top = (classify.results ?? []).prefix(6).map { "\($0.identifier)=\(String(format: "%.2f", $0.confidence))" }
    let faceCount = faces.results?.count ?? 0
    let sharp = sharpness(picture), light = brightness(picture)
    let lands = !paper.isDisjoint(with: labels) && faceCount == 0 && sharp >= 40 && light >= 14
    print("\(lands ? "LANDS" : "misses")\t\(path)\tlabels=\(labels.joined(separator: ","))\tfaces=\(faceCount)\tsharp=\(Int(sharp))\tlight=\(Int(light))\ttop=\(top.joined(separator: ","))")
}
