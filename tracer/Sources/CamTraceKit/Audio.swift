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
    // The strike is the loudest sharp onset in the clip: among windows that jump well
    // clear of the preceding half second, take the one with the most energy. (Picking
    // the biggest *ratio* instead falls for quiet clicks after silence, such as the
    // start of a recording.)
    var best = -1, bestScore: Float = 0, bestEnergy: Float = 0
    var fallback = -1, fallbackScore: Float = 0
    let skip = max(5, Int(0.3 / 0.004))
    for k in skip..<n {
        let lo = max(0, k - back)
        var prior = Array(energy[lo..<(k - 1)])
        prior.sort()
        let floor = prior[prior.count / 2] + 1e-9
        let ratio = energy[k] / floor
        if ratio > fallbackScore { fallbackScore = ratio; fallback = k }
        if ratio >= 12 && energy[k] > bestEnergy { bestEnergy = energy[k]; bestScore = ratio; best = k }
    }
    if best < 0 { best = fallback; bestScore = fallbackScore }
    if ProcessInfo.processInfo.environment["CAMTRACE_AUDIO"] != nil {
        var rows: [(Double, Float, Float)] = []
        for k in skip..<n {
            let lo = max(0, k - back)
            var prior = Array(energy[lo..<(k - 1)]); prior.sort()
            let ratio = energy[k] / (prior[prior.count / 2] + 1e-9)
            if ratio >= 12 && energy[k] >= energy[max(0, k - 1)] && (k + 1 >= n || energy[k] >= energy[k + 1]) { rows.append((Double(k) * 0.004, ratio, energy[k])) }
        }
        rows.sort { $0.2 > $1.2 }
        for r in rows.prefix(10) { print(String(format: "  onset %.3fs ratio %.0f energy %.5f", (startTime ?? 0) + r.0, r.1, r.2)) }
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

/// The strongest distinct onsets in the clip, loudest first. A strike is usually
/// the loudest, but so is someone grabbing the phone to stop recording, so the
/// caller checks each against the video.
func impactCandidates(url: URL, limit: Int = 4) async throws -> [Impact] {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
    let reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
    ])
    reader.add(out)
    guard reader.startReading() else { return [] }
    var rate = 44100.0, channels = 1
    var startTime: Double?
    var mono: [Float] = []
    while let s = out.copyNextSampleBuffer() {
        if let fd = CMSampleBufferGetFormatDescription(s), let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee {
            rate = asbd.mSampleRate; channels = max(1, Int(asbd.mChannelsPerFrame))
        }
        if startTime == nil { startTime = CMSampleBufferGetPresentationTimeStamp(s).seconds }
        guard let bb = CMSampleBufferGetDataBuffer(s) else { continue }
        let len = CMBlockBufferGetDataLength(bb)
        var data = [Int16](repeating: 0, count: len / 2)
        data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: len, destination: $0.baseAddress!) }
        var i = 0
        while i < data.count { mono.append(Float(data[i]) / 32768); i += channels }
    }
    guard mono.count > Int(rate * 0.5) else { return [] }
    let win = max(1, Int(rate * 0.004))
    let n = mono.count / win
    var energy = [Float](repeating: 0, count: n)
    for k in 0..<n {
        var e: Float = 0
        for j in max(1, k * win)..<(k + 1) * win { let d = mono[j] - mono[j - 1]; e += d * d }
        energy[k] = e / Float(win)
    }
    let back = 125
    var onsets: [(k: Int, ratio: Float, energy: Float)] = []
    for k in 75..<n {
        var prior = Array(energy[max(0, k - back)..<(k - 1)])
        prior.sort()
        let ratio = energy[k] / (prior[prior.count / 2] + 1e-9)
        if ratio >= 12 { onsets.append((k, ratio, energy[k])) }
    }
    onsets.sort { $0.energy > $1.energy }
    var picked: [(k: Int, ratio: Float, energy: Float)] = []
    for o in onsets where !picked.contains(where: { abs($0.k - o.k) < 125 }) {
        picked.append(o)
        if picked.count == limit { break }
    }
    return picked.map { o in
        // Walk back to where this burst began: the first window of the run above the onset bar.
        var k = o.k
        while k > 1 && energy[k - 1] > o.energy * 0.05 && o.k - k < 10 { k -= 1 }
        let lo = k * win, hi = min(mono.count, lo + win)
        var peak: Float = 0
        for j in lo..<hi { peak = max(peak, abs(mono[j])) }
        var idx = lo
        for j in lo..<hi where abs(mono[j]) >= peak / 2 { idx = j; break }
        return Impact(time: (startTime ?? 0) + Double(idx) / rate, strength: Double(o.ratio), source: "audio")
    }
}
