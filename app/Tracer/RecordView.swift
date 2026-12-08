import AVFoundation
import CamTraceKit
import SwiftUI

/// Full-screen camera: start recording, hit the shot, stop once the ball has landed.
struct RecordView: View {
    let onFinish: (URL, KnownCamera) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var camera = CameraController()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if case .unavailable(let reason) = camera.state {
                VStack(spacing: 16) {
                    Text(reason)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("Close") { dismiss() }
                        .buttonStyle(SonnaButtonStyle(variant: .soft))
                        .frame(width: 160)
                }
                .padding(32)
            } else {
                CameraPreview(session: camera.session).ignoresSafeArea()
                controls
            }
        }
        .statusBarHidden()
        .task { await camera.start() }
        .onDisappear { camera.shutDown() }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .disabled(camera.state == .recording || camera.state == .finishing)
                .opacity(camera.state == .recording ? 0 : 1)
                Spacer()
                if camera.state == .recording, camera.turn == 0, let start = camera.startedAt {
                    TimelineView(.periodic(from: start, by: 0.5)) { context in
                        Text(Self.clock(context.date.timeIntervalSince(start)))
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color.red, in: Capsule())
                    }
                }
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal, 16)

            Spacer()

            if camera.turn == 0 {
                hintLabel
            }

            Button {
                if camera.state == .recording {
                    camera.stopRecording()
                } else {
                    camera.record { url, known in
                        onFinish(url, known)
                        dismiss()
                    }
                }
            } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                    RoundedRectangle(cornerRadius: camera.state == .recording ? 6 : 32)
                        .fill(Color.red)
                        .frame(width: camera.state == .recording ? 30 : 62, height: camera.state == .recording ? 30 : 62)
                        .animation(.easeOut(duration: 0.15), value: camera.state)
                }
            }
            .disabled(camera.state == .starting || camera.state == .finishing)
            .opacity(camera.state == .starting ? 0.4 : 1)
            .accessibilityLabel(camera.state == .recording ? "Stop recording" : "Start recording")
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .overlay(alignment: camera.turn > 0 ? .leading : .trailing) {
            // Held on its side: the screen stays as it is, so the writing is turned to read
            // the right way up, along what is now the bottom edge of the picture.
            if camera.turn != 0 {
                HStack(spacing: 10) {
                    if camera.state == .recording, let start = camera.startedAt {
                        TimelineView(.periodic(from: start, by: 0.5)) { context in
                            Text(Self.clock(context.date.timeIntervalSince(start)))
                                .font(.system(size: 15, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Color.red, in: Capsule())
                        }
                    }
                    hintLabel
                }
                .fixedSize()
                .rotationEffect(.degrees(camera.turn))
                .frame(width: 44, height: 420)
                .padding(.horizontal, 14)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: camera.turn)
    }

    private var hintLabel: some View {
        Text(hint)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black.opacity(0.45), in: Capsule())
    }

    private var hint: String {
        switch camera.state {
        case .starting: return "Starting the camera"
        case .recording: return "Stop once the ball has landed"
        case .finishing: return "Saving"
        default:
            if abs(camera.rollDegrees) > 3 { return "Level the phone: it is leaning \(Int(abs(camera.rollDegrees).rounded()))°" }
            return "Stand behind the player, keep the phone still, then record"
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The live camera picture.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
