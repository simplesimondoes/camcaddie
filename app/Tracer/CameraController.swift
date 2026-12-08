import AVFoundation
import CamTraceKit
import CoreMotion
import Observation

/// Records a shot with the back camera and notes what an imported clip cannot tell us:
/// the lens (from the camera's field of view) and the phone's tilt (from its motion sensor).
@MainActor
@Observable
final class CameraController: NSObject, AVCaptureFileOutputRecordingDelegate {
    enum State: Equatable {
        case starting
        case ready
        case recording
        case finishing
        case unavailable(String)
    }

    var state: State = .starting
    var startedAt: Date?
    /// Current tilt of the lens above the horizon, degrees. Shown so the phone can be set level.
    var pitchDegrees = 0.0
    /// Sideways lean of the phone away from upright or from lying on its side, degrees.
    /// The tracer assumes a level horizon.
    var rollDegrees = 0.0
    /// How far to turn writing on the screen so it reads the right way up: 0 with the phone
    /// upright, 90 or -90 with it on its side. The screen itself does not turn.
    var turn = 0.0

    @ObservationIgnored nonisolated(unsafe) let session = AVCaptureSession()
    @ObservationIgnored private nonisolated(unsafe) let output = AVCaptureMovieFileOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "camera")
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var focalPixels = 0.0
    @ObservationIgnored private var pitchSamples: [Double] = []
    @ObservationIgnored private var onFinish: ((URL, KnownCamera) -> Void)?
    /// Works out which way up the recording should be from how the phone is held.
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            state = .unavailable("Camera access is off. Turn it on for Tracer in Settings."); return
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            state = .unavailable("Microphone access is off. The strike is found by its sound, so turn it on for Tracer in Settings."); return
        }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            state = .unavailable("This device has no back camera."); return
        }
        let session = session, output = output
        let focal: Double? = await withCheckedContinuation { done in
            queue.async {
                done.resume(returning: Self.configure(session: session, output: output, camera: camera))
            }
        }
        guard let focal else { state = .unavailable("The camera could not be started."); return }
        focalPixels = focal
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        startMotion()
        state = .ready
    }

    /// Sets the session up for 4K at 60 frames a second (falling back to what the phone has)
    /// and returns the focal length in pixels of the recorded frame.
    private nonisolated static func configure(session: AVCaptureSession, output: AVCaptureMovieFileOutput, camera: AVCaptureDevice) -> Double? {
        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        guard let video = try? AVCaptureDeviceInput(device: camera), session.canAddInput(video) else { session.commitConfiguration(); return nil }
        session.addInput(video)
        if let mic = AVCaptureDevice.default(for: .audio), let audio = try? AVCaptureDeviceInput(device: mic), session.canAddInput(audio) {
            session.addInput(audio)
        }
        guard session.canAddOutput(output) else { session.commitConfiguration(); return nil }
        session.addOutput(output)

        // Standard dynamic range, 8-bit: the tracer reads plain 8-bit frames.
        func pick(_ w: Int32, _ h: Int32, _ fps: Double) -> AVCaptureDevice.Format? {
            camera.formats.first { f in
                let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                return d.width == w && d.height == h
                    && CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                    && f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= fps }
            }
        }
        var fps = 60.0
        var format = pick(3840, 2160, 60) ?? pick(1920, 1080, 60)
        if format == nil { fps = 30; format = pick(3840, 2160, 30) ?? pick(1920, 1080, 30) }
        if let format, (try? camera.lockForConfiguration()) != nil {
            camera.activeFormat = format
            let frame = CMTime(value: 1, timescale: CMTimeScale(fps))
            camera.activeVideoMinFrameDuration = frame
            camera.activeVideoMaxFrameDuration = frame
            camera.unlockForConfiguration()
        }
        if let connection = output.connection(with: .video) {
            // Upright to begin with, and set again from how the phone is held when recording starts.
            // Stabilisation off, because it crops the picture by an amount we cannot read back.
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .off }
        }
        session.commitConfiguration()
        session.startRunning()

        let dims = CMVideoFormatDescriptionGetDimensions(camera.activeFormat.formatDescription)
        let fov = Double(camera.activeFormat.videoFieldOfView)
        guard fov > 1 else { return nil }
        return Double(dims.width) / 2 / tan(fov * .pi / 360)
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                // The back camera looks along the phone's -z axis; gravity's z part is how far that points up.
                self.pitchDegrees = asin(max(-1, min(1, g.z))) * 180 / .pi
                // Lean is measured from the nearest of upright and on its side, so a phone held wide can be levelled too.
                let lean = atan2(g.x, -g.y) * 180 / .pi
                self.rollDegrees = lean - (lean / 90).rounded() * 90
                // Clearly on its side before the writing turns, and clearly upright before it turns back.
                if abs(g.x) > 0.75, abs(g.y) < 0.5 { self.turn = g.x < 0 ? 90 : -90 }
                else if g.y < -0.75, abs(g.x) < 0.5 { self.turn = 0 }
                if self.state == .recording { self.pitchSamples.append(self.pitchDegrees) }
            }
        }
    }

    func record(onFinish: @escaping (URL, KnownCamera) -> Void) {
        guard state == .ready else { return }
        self.onFinish = onFinish
        pitchSamples = []
        let url = TraceModel.clipsFolder().appendingPathComponent(UUID().uuidString + ".mov")
        // A phone held on its side records a wide clip, the right way up.
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture, let connection = output.connection(with: .video),
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        output.startRecording(to: url, recordingDelegate: self)
        startedAt = Date()
        state = .recording
    }

    func stopRecording() {
        guard state == .recording else { return }
        state = .finishing
        output.stopRecording()
    }

    func shutDown() {
        motion.stopDeviceMotionUpdates()
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                                from connections: [AVCaptureConnection], error: Error?) {
        // A recording that hit a limit still reports an error but leaves a usable file.
        let usable = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true
        Task { @MainActor in
            guard usable else { self.state = .unavailable("The recording could not be saved."); return }
            let sorted = self.pitchSamples.sorted()
            let pitch = sorted.isEmpty ? self.pitchDegrees : sorted[sorted.count / 2]
            self.onFinish?(url, KnownCamera(focalPixels: self.focalPixels, pitchDegrees: pitch))
            self.onFinish = nil
        }
    }
}
