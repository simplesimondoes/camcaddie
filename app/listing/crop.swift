import AVFoundation
// crop.swift in.mov out.mov width: keeps the full height and the middle `width` pixels of the upright picture.
let a = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let keep = CGFloat(Double(a[3])!)
let sem = DispatchSemaphore(value: 0)
Task {
    let comp = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
    let track = try await asset.loadTracks(withMediaType: .video)[0]
    let upright = try await track.load(.preferredTransform)
    let full = comp.renderSize
    let off = ((full.width - keep) / 2).rounded()
    let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
    layer.setTransform(upright.concatenating(CGAffineTransform(translationX: -off, y: 0)), at: .zero)
    let whole = AVMutableVideoCompositionInstruction()
    whole.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
    whole.layerInstructions = [layer]
    comp.instructions = [whole]
    comp.renderSize = CGSize(width: keep, height: full.height)
    comp.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
    comp.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
    comp.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
    let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHEVCHighestQuality)!
    ex.videoComposition = comp
    try? FileManager.default.removeItem(atPath: a[2])
    try await ex.export(to: URL(fileURLWithPath: a[2]), as: .mov)
    print("offset", off, "size", keep, full.height)
    sem.signal()
}
sem.wait()
