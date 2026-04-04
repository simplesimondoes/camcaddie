import { VideoCompositor } from '../poc/VideoCompositor'
import './PocPage.css'

export function PocPage() {
  return (
    <div className="poc-page">
      <div className="container">
        <div className="poc-header">
          <div className="section-label">Technical proof of concept</div>
          <h1 className="section-title">On-device video compositing.</h1>
          <p className="section-subtitle">
            This page tests the hardest technical assumptions: can we overlay golf graphics onto video,
            animate a shot tracer, and export the composited result — all in the browser, with no server?
          </p>
        </div>

        <div className="poc-instructions">
          <div className="poc-step">
            <span className="poc-step-num">1</span>
            <div>
              <strong>Import a video</strong>
              <p>Select any .mp4 or .webm file from your computer.</p>
            </div>
          </div>
          <div className="poc-step">
            <span className="poc-step-num">2</span>
            <div>
              <strong>Set tracer points</strong>
              <p>Click on the video to set an impact point, then click again for the landing point.</p>
            </div>
          </div>
          <div className="poc-step">
            <span className="poc-step-num">3</span>
            <div>
              <strong>Preview</strong>
              <p>Play the video to see the overlay and tracer animation live.</p>
            </div>
          </div>
          <div className="poc-step">
            <span className="poc-step-num">4</span>
            <div>
              <strong>Export</strong>
              <p>Export a composited .mp4 with overlays and tracer baked in.</p>
            </div>
          </div>
        </div>

        <VideoCompositor />

        <div className="poc-notes">
          <h3>Technical notes</h3>
          <ul>
            <li><strong>WebCodecs API</strong> is used for hardware-accelerated frame decoding and encoding.</li>
            <li><strong>Canvas 2D</strong> composites the overlay graphics and tracer onto each frame.</li>
            <li><strong>mp4-muxer</strong> packages the encoded frames into a playable .mp4 container.</li>
            <li>All processing happens <strong>on-device</strong>. No video data leaves your browser.</li>
            <li>Audio passthrough is attempted via mp4-muxer. If the source format is incompatible, export will be video-only.</li>
            <li>Target environment: Desktop Chrome on macOS. Other browsers may not support WebCodecs.</li>
          </ul>
        </div>
      </div>
    </div>
  )
}
