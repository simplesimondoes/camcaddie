import AVFoundation

struct Impact: Codable {
    var time: Double      // seconds, video timeline
    var strength: Double  // onset energy relative to the preceding half second
    var source: String    // "audio" or "manual"
}

/// Finds the strike: the sharpest broadband onset in the audio track.
/// Works on the first difference of the signal so wind rumble and voices,
/// which are mostly low frequency, score far below a club-on-ball click.
func detectImpact(url: URL) async throws -> Impact? {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ])
    reader.add(out)
    guard reader.startReading() else { return nil }

    var rate = 44100.0
    var channels = 1
    var startTime: Double?
    var mono: [Float] = []
    while let s = out.copyNextSampleBuffer() {
        if let fd = CMSampleBufferGetFormatDescription(s),
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
            rate = asbd.mSampleRate
            channels = max(1, Int(asbd.mChannelsPerFrame))
        }
        if startTime == nil { startTime = CMSampleBufferGetPresentationTimeStamp(s).seconds }
        guard let bb = CMSampleBufferGetDataBuffer(s) else { continue }
        let len = CMBlockBufferGetDataLength(bb)
        var data = [Int16](repeating: 0, count: len / 2)
        data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: len, destination: $0.baseAddress!) }
        var i = 0
        while i < data.count { mono.append(Float(data[i]) / 32768); i += channels }
    }
    guard mono.count > Int(rate * 0.2) else { return nil }

    let win = max(1, Int(rate * 0.004))
    let n = mono.count / win
    var energy = [Float](repeating: 0, count: n)
    for k in 0..<n {
        var e: Float = 0
        let lo = max(1, k * win)
        for j in lo..<(k + 1) * win { let d = mono[j] - mono[j - 1]; e += d * d }
        energy[k] = e / Float(win)
    }
    let back = Int(0.5 / 0.004)
    var best = -1, bestScore: Float = 0
    for k in 5..<n {
        let lo = max(0, k - back)
        var prior = Array(energy[lo..<(k - 1)])
        prior.sort()
        let floor = prior[prior.count / 2] + 1e-9
        // Demand absolute loudness too, so silence-to-hiss steps do not win.
        let score = energy[k] / floor * min(1, energy[k] / 1e-4)
        if score > bestScore { bestScore = score; best = k }
    }
    guard best >= 0 else { return nil }
    // Refine to the first sample in the window that reaches half the peak.
    let lo = best * win, hi = min(mono.count, lo + win)
    var peak: Float = 0
    for j in lo..<hi { peak = max(peak, abs(mono[j])) }
    var idx = lo
    for j in lo..<hi where abs(mono[j]) >= peak / 2 { idx = j; break }
    return Impact(time: (startTime ?? 0) + Double(idx) / rate, strength: Double(bestScore), source: "audio")
}
