import AVKit
import CamTraceKit
import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var model = TraceModel()
    @State private var pick: PhotosPickerItem?
    @State private var showFiles = false

    var body: some View {
        ZStack {
            Sonna.paper.ignoresSafeArea()
            switch model.phase {
            case .idle: start
            case .working(let status): working(status)
            case .done(let result): ResultView(result: result) { model.reset() }
            case .failed(let message): failed(message)
            }
        }
        .tint(Sonna.ink)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            model.phase = .working("Loading the clip")
            Task {
                if let clip = try? await item.loadTransferable(type: PickedClip.self) {
                    model.trace(clip.url)
                } else {
                    model.phase = .failed("That clip could not be loaded from your library.")
                }
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let copy = try? TraceModel.importCopy(of: url) {
                model.trace(copy)
            } else {
                model.phase = .failed("That file could not be opened.")
            }
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Shot Tracer").sonnaLabel()
                .padding(.top, 24)
            Text("Add a tracer to\nyour golf shot").sonnaDisplay()
                .padding(.top, 10)
            Text("Pick a clip and the ball's flight is drawn onto it, ready to post.")
                .sonnaBody()
                .padding(.top, 12)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                tip("1", "Film from behind the player")
                tip("2", "Keep the camera still, on a tripod if you can")
                tip("3", "Leave the sound on: the strike is found by ear")
            }
            .padding(.top, 28)

            Spacer()

            PhotosPicker(selection: $pick, matching: .videos, preferredItemEncoding: .current) {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(SonnaButtonStyle())
            Button { showFiles = true } label: {
                Text("Choose from Files")
            }
            .buttonStyle(SonnaButtonStyle(variant: .quiet))
            .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func tip(_ number: String, _ text: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(number)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Sonna.signalInk)
                    .frame(width: 26, height: 26)
                    .background(Sonna.signal, in: Circle())
                Text(text)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Sonna.ink)
                Spacer()
            }
            .padding(.vertical, 14)
            Rectangle().fill(Sonna.line).frame(height: 1)
        }
    }

    private func working(_ status: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(Sonna.ink)
            Text(status)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .multilineTextAlignment(.center)
            Text("A 4K clip takes around half a minute.").sonnaBody()
        }
        .padding(24)
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("Not traced").sonnaLabel()
            Text(message)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Sonna.ink)
                .padding(.top, 10)
            Spacer()
            Button("Try another clip") { model.reset() }
                .buttonStyle(SonnaButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}

struct ResultView: View {
    let result: TraceResult
    let again: () -> Void
    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 0) {
            // The player takes the clip's own shape, so there are no bars beside it.
            VideoPlayer(player: player)
                .aspectRatio(CGFloat(max(1, result.width)) / CGFloat(max(1, result.height)), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 8)

            VStack(spacing: 0) {
                Rectangle().fill(Sonna.line).frame(height: 1)
                SonnaRow(label: "Tracer", value: result.fullFlight ? "Whole flight" : "Up to last sighting")
                SonnaRow(label: "Ball followed", value: String(format: "%.1f s", result.trackedSeconds))
            }
            .padding(.top, 14)

            ShareLink(item: result.output) {
                Label("Share or save", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SonnaButtonStyle())
            .padding(.top, 14)
            Button("Trace another clip", action: again)
                .buttonStyle(SonnaButtonStyle(variant: .quiet))
                .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .onAppear {
            let p = AVPlayer(url: result.output)
            player = p
            // Start just before the swing rather than at the top of a long clip.
            let lead = CMTime(seconds: max(0, result.impactSeconds - 2.5), preferredTimescale: 600)
            p.seek(to: lead, toleranceBefore: .zero, toleranceAfter: .zero) { _ in p.play() }
        }
        .onDisappear { player?.pause() }
    }
}
