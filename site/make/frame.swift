import AVFoundation
import AppKit
let a = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let g = AVAssetImageGenerator(asset: asset)
g.appliesPreferredTrackTransform = true
g.maximumSize = CGSize(width: 1440, height: 1440)
g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
let img = try g.copyCGImage(at: CMTime(seconds: Double(a[2])!, preferredTimescale: 600), actualTime: nil)
let rep = NSBitmapImageRep(cgImage: img)
try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])!.write(to: URL(fileURLWithPath: a[3]))
print(img.width, img.height, CMTimeGetSeconds(asset.duration))
