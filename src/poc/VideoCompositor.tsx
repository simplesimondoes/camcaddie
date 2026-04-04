import { useRef, useState, useCallback, useEffect } from 'react'
import { exportVideo } from './exporter'
import './VideoCompositor.css'

interface Point {
  x: number // 0-1 normalised
  y: number // 0-1 normalised
}

interface TracerState {
  impact: Point | null
  landing: Point | null
}

export function VideoCompositor() {
  const videoRef = useRef<HTMLVideoElement>(null)
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const containerRef = useRef<HTMLDivElement>(null)
  const animFrameRef = useRef<number>(0)

  const [videoFile, setVideoFile] = useState<File | null>(null)
  const [videoUrl, setVideoUrl] = useState<string | null>(null)
  const [videoReady, setVideoReady] = useState(false)
  const [isPlaying, setIsPlaying] = useState(false)
  const [tracer, setTracer] = useState<TracerState>({ impact: null, landing: null })
  const [showOverlay, setShowOverlay] = useState(true)
  const [showTracer, setShowTracer] = useState(true)

  // Export state
  const [exporting, setExporting] = useState(false)
  const [exportProgress, setExportProgress] = useState(0)
  const [exportError, setExportError] = useState<string | null>(null)

  // Check WebCodecs support
  const [hasWebCodecs] = useState(() =>
    typeof VideoDecoder !== 'undefined' && typeof VideoEncoder !== 'undefined'
  )

  // Handle file selection
  const handleFileChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return

    // Clean up previous URL
    if (videoUrl) URL.revokeObjectURL(videoUrl)

    setVideoFile(file)
    setVideoUrl(URL.createObjectURL(file))
    setVideoReady(false)
    setTracer({ impact: null, landing: null })
    setExportError(null)
  }, [videoUrl])

  // When video is loaded
  const handleVideoLoaded = useCallback(() => {
    setVideoReady(true)
    const video = videoRef.current
    const canvas = canvasRef.current
    if (!video || !canvas) return

    canvas.width = video.videoWidth
    canvas.height = video.videoHeight
  }, [])

  // Draw a single frame with overlays
  const drawFrame = useCallback((
    ctx: CanvasRenderingContext2D,
    video: HTMLVideoElement,
    width: number,
    height: number,
    currentTime: number,
    duration: number,
  ) => {
    // Draw the video frame
    ctx.drawImage(video, 0, 0, width, height)

    // Draw golf overlay (scorecard)
    if (showOverlay) {
      drawGolfOverlay(ctx, width, height)
    }

    // Draw tracer
    if (showTracer && tracer.impact && tracer.landing && duration > 0) {
      drawTracerArc(ctx, width, height, tracer.impact, tracer.landing, currentTime, duration)
    }
  }, [showOverlay, showTracer, tracer])

  // Animation loop for preview
  useEffect(() => {
    if (!videoReady || !videoUrl) return

    const video = videoRef.current
    const canvas = canvasRef.current
    if (!video || !canvas) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return

    let running = true

    const render = () => {
      if (!running) return
      drawFrame(ctx, video, canvas.width, canvas.height, video.currentTime, video.duration)
      animFrameRef.current = requestAnimationFrame(render)
    }

    render()

    return () => {
      running = false
      cancelAnimationFrame(animFrameRef.current)
    }
  }, [videoReady, videoUrl, drawFrame])

  // Handle play/pause
  const togglePlay = useCallback(() => {
    const video = videoRef.current
    if (!video) return

    if (video.paused) {
      video.play()
      setIsPlaying(true)
    } else {
      video.pause()
      setIsPlaying(false)
    }
  }, [])

  // Handle video ended
  const handleVideoEnded = useCallback(() => {
    setIsPlaying(false)
  }, [])

  // Handle canvas click for tracer points
  const handleCanvasClick = useCallback((e: React.MouseEvent<HTMLCanvasElement>) => {
    const canvas = canvasRef.current
    if (!canvas) return

    const rect = canvas.getBoundingClientRect()
    const x = (e.clientX - rect.left) / rect.width
    const y = (e.clientY - rect.top) / rect.height

    setTracer(prev => {
      if (!prev.impact) {
        return { impact: { x, y }, landing: null }
      }
      if (!prev.landing) {
        return { ...prev, landing: { x, y } }
      }
      // Both set — start over with new impact
      return { impact: { x, y }, landing: null }
    })
  }, [])

  // Reset tracer
  const resetTracer = useCallback(() => {
    setTracer({ impact: null, landing: null })
  }, [])

  // Export
  const handleExport = useCallback(async () => {
    if (!videoFile || !videoRef.current) return

    setExporting(true)
    setExportProgress(0)
    setExportError(null)

    try {
      const blob = await exportVideo({
        file: videoFile,
        videoElement: videoRef.current,
        drawOverlay: showOverlay ? drawGolfOverlay : undefined,
        tracer: showTracer ? tracer : { impact: null, landing: null },
        onProgress: setExportProgress,
      })

      // Trigger download
      const url = URL.createObjectURL(blob)
      const a = document.createElement('a')
      a.href = url
      a.download = `cam-caddie-${Date.now()}.mp4`
      a.click()
      URL.revokeObjectURL(url)
    } catch (err) {
      console.error('Export failed:', err)
      setExportError(err instanceof Error ? err.message : 'Export failed')
    } finally {
      setExporting(false)
    }
  }, [videoFile, showOverlay, showTracer, tracer])

  // Tracer status text
  const tracerStatus = !tracer.impact
    ? 'Click on the video to set impact point'
    : !tracer.landing
      ? 'Click to set landing point'
      : 'Tracer set — click to reset and place new points'

  return (
    <div className="compositor">
      {/* File import */}
      {!videoUrl && (
        <div className="compositor-import">
          <div className="import-dropzone">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="40" height="40">
              <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" />
              <polyline points="17 8 12 3 7 8" />
              <line x1="12" y1="3" x2="12" y2="15" />
            </svg>
            <h3>Import a video file</h3>
            <p>Select an .mp4 or .webm file from your computer</p>
            <label className="btn btn-primary import-btn">
              Choose File
              <input
                type="file"
                accept="video/mp4,video/webm,video/quicktime"
                onChange={handleFileChange}
                hidden
              />
            </label>
            {!hasWebCodecs && (
              <p className="import-warning">
                Your browser does not support WebCodecs. Export will not work.
                Please use Chrome 94+ on desktop.
              </p>
            )}
          </div>
        </div>
      )}

      {/* Video + Canvas */}
      {videoUrl && (
        <div className="compositor-workspace">
          <div className="compositor-canvas-area" ref={containerRef}>
            {/* Hidden video element for decoding */}
            <video
              ref={videoRef}
              src={videoUrl}
              onLoadedMetadata={handleVideoLoaded}
              onEnded={handleVideoEnded}
              onPause={() => setIsPlaying(false)}
              onPlay={() => setIsPlaying(true)}
              playsInline
              style={{ display: 'none' }}
            />

            {/* Canvas for preview */}
            <canvas
              ref={canvasRef}
              className="compositor-canvas"
              onClick={handleCanvasClick}
            />

            {/* Tracer point indicators */}
            {tracer.impact && (
              <div
                className="tracer-point tracer-impact"
                style={{ left: `${tracer.impact.x * 100}%`, top: `${tracer.impact.y * 100}%` }}
              >
                <span className="tracer-point-label">Impact</span>
              </div>
            )}
            {tracer.landing && (
              <div
                className="tracer-point tracer-landing"
                style={{ left: `${tracer.landing.x * 100}%`, top: `${tracer.landing.y * 100}%` }}
              >
                <span className="tracer-point-label">Landing</span>
              </div>
            )}

            {/* Play button overlay */}
            {videoReady && !isPlaying && (
              <button className="compositor-play-btn" onClick={togglePlay}>
                &#9654;
              </button>
            )}
          </div>

          {/* Controls */}
          <div className="compositor-controls">
            <div className="controls-left">
              <button className="btn btn-secondary" onClick={togglePlay} disabled={!videoReady}>
                {isPlaying ? 'Pause' : 'Play'}
              </button>
              <label className="control-toggle">
                <input type="checkbox" checked={showOverlay} onChange={e => setShowOverlay(e.target.checked)} />
                <span>Scorecard overlay</span>
              </label>
              <label className="control-toggle">
                <input type="checkbox" checked={showTracer} onChange={e => setShowTracer(e.target.checked)} />
                <span>Shot tracer</span>
              </label>
            </div>
            <div className="controls-right">
              <button className="btn btn-secondary" onClick={resetTracer}>
                Reset Tracer
              </button>
              <label className="btn btn-secondary">
                Change Video
                <input
                  type="file"
                  accept="video/mp4,video/webm,video/quicktime"
                  onChange={handleFileChange}
                  hidden
                />
              </label>
            </div>
          </div>

          {/* Tracer status */}
          <div className="compositor-tracer-status">
            <span className={`tracer-status-dot ${tracer.impact && tracer.landing ? 'complete' : tracer.impact ? 'partial' : ''}`} />
            {tracerStatus}
          </div>

          {/* Export */}
          <div className="compositor-export">
            {exporting ? (
              <div className="export-progress">
                <div className="export-progress-bar">
                  <div className="export-progress-fill" style={{ width: `${exportProgress}%` }} />
                </div>
                <span className="export-progress-text">Exporting... {Math.round(exportProgress)}%</span>
              </div>
            ) : (
              <button
                className="btn btn-primary export-btn"
                onClick={handleExport}
                disabled={!videoReady || !hasWebCodecs}
              >
                Export Composited Video
              </button>
            )}
            {exportError && (
              <div className="export-error">
                <strong>Export error:</strong> {exportError}
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  )
}

/**
 * Draw the hardcoded golf scorecard overlay.
 * This is a simplified version — in the real product, this would be data-driven
 * and template-styled.
 */
export function drawGolfOverlay(
  ctx: CanvasRenderingContext2D,
  width: number,
  height: number,
) {
  const scale = width / 1920 // Scale relative to 1080p
  const padding = 20 * scale
  const boxW = 200 * scale
  const boxH = 120 * scale
  const x = width - boxW - padding
  const y = padding

  // Background
  ctx.save()
  ctx.globalAlpha = 0.85
  ctx.fillStyle = '#1a3a2a'
  roundRect(ctx, x, y, boxW, boxH, 8 * scale)
  ctx.fill()
  ctx.globalAlpha = 1

  // Left accent bar
  ctx.fillStyle = '#c8a96e'
  ctx.fillRect(x, y, 3 * scale, boxH)

  // Hole info
  ctx.fillStyle = '#c8a96e'
  ctx.font = `${10 * scale}px 'DM Sans', sans-serif`
  // letterSpacing on canvas has limited browser support, so we just use fillText
  ctx.fillText('HOLE 1 · PAR 4 · 380 YDS', x + 14 * scale, y + 22 * scale)

  // Divider
  ctx.fillStyle = 'rgba(255,255,255,0.1)'
  ctx.fillRect(x + 14 * scale, y + 34 * scale, boxW - 28 * scale, 1)

  // Player 1
  ctx.fillStyle = '#ffffff'
  ctx.font = `${14 * scale}px 'DM Sans', sans-serif`
  ctx.fillText('Simon', x + 14 * scale, y + 58 * scale)
  ctx.fillStyle = '#c8a96e'
  ctx.font = `600 ${14 * scale}px 'DM Sans', sans-serif`
  ctx.textAlign = 'right'
  ctx.fillText('+1', x + boxW - 14 * scale, y + 58 * scale)

  // Player 2
  ctx.textAlign = 'left'
  ctx.fillStyle = '#ffffff'
  ctx.font = `${14 * scale}px 'DM Sans', sans-serif`
  ctx.fillText('James', x + 14 * scale, y + 82 * scale)
  ctx.fillStyle = '#c8a96e'
  ctx.font = `600 ${14 * scale}px 'DM Sans', sans-serif`
  ctx.textAlign = 'right'
  ctx.fillText('E', x + boxW - 14 * scale, y + 82 * scale)

  // Cam Caddie watermark (bottom-left, subtle)
  ctx.textAlign = 'left'
  ctx.globalAlpha = 0.4
  ctx.fillStyle = '#ffffff'
  ctx.font = `${10 * scale}px 'DM Sans', sans-serif`
  ctx.fillText('Cam Caddie', padding, height - padding)
  ctx.globalAlpha = 1

  ctx.restore()
}

/**
 * Draw the animated tracer arc between impact and landing points.
 * The arc animates progressively over the first 40% of the video duration,
 * starting at 5% of the timeline.
 */
export function drawTracerArc(
  ctx: CanvasRenderingContext2D,
  width: number,
  height: number,
  impact: Point,
  landing: Point,
  currentTime: number,
  duration: number,
) {
  const progress = duration > 0 ? currentTime / duration : 0

  // Tracer animates between 5% and 45% of the video
  const tracerStart = 0.05
  const tracerEnd = 0.45
  const tracerProgress = Math.max(0, Math.min(1, (progress - tracerStart) / (tracerEnd - tracerStart)))

  if (tracerProgress <= 0) return

  const ix = impact.x * width
  const iy = impact.y * height
  const lx = landing.x * width
  const ly = landing.y * height

  // Control point for the arc — above the midpoint
  const midX = (ix + lx) / 2
  const dist = Math.hypot(lx - ix, ly - iy)
  const arcHeight = Math.min(dist * 0.6, height * 0.4)
  const cpY = Math.min(iy, ly) - arcHeight

  ctx.save()

  // Draw the full path to measure total length
  const path = new Path2D()
  path.moveTo(ix, iy)
  path.quadraticCurveTo(midX, cpY, lx, ly)

  // Draw the animated portion using dash offset technique
  // Approximate arc length
  const arcLen = approximateQuadLength(ix, iy, midX, cpY, lx, ly)

  // Tracer trail (fading)
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.3)'
  ctx.lineWidth = Math.max(2, width / 500)
  ctx.setLineDash([arcLen * tracerProgress, arcLen])
  ctx.beginPath()
  ctx.moveTo(ix, iy)
  ctx.quadraticCurveTo(midX, cpY, lx, ly)
  ctx.stroke()

  // Tracer main line (bright)
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.9)'
  ctx.lineWidth = Math.max(3, width / 400)
  ctx.setLineDash([arcLen * tracerProgress, arcLen])
  ctx.shadowColor = 'rgba(255, 255, 255, 0.5)'
  ctx.shadowBlur = 8
  ctx.beginPath()
  ctx.moveTo(ix, iy)
  ctx.quadraticCurveTo(midX, cpY, lx, ly)
  ctx.stroke()
  ctx.shadowBlur = 0
  ctx.setLineDash([])

  // Ball position along the arc
  if (tracerProgress > 0 && tracerProgress < 1) {
    const t = tracerProgress
    const bx = (1 - t) * (1 - t) * ix + 2 * (1 - t) * t * midX + t * t * lx
    const by = (1 - t) * (1 - t) * iy + 2 * (1 - t) * t * cpY + t * t * ly

    ctx.beginPath()
    ctx.arc(bx, by, Math.max(4, width / 300), 0, Math.PI * 2)
    ctx.fillStyle = 'white'
    ctx.shadowColor = 'rgba(255, 255, 255, 0.8)'
    ctx.shadowBlur = 12
    ctx.fill()
    ctx.shadowBlur = 0
  }

  // Impact point marker
  ctx.beginPath()
  ctx.arc(ix, iy, Math.max(3, width / 400), 0, Math.PI * 2)
  ctx.fillStyle = 'rgba(200, 169, 110, 0.9)'
  ctx.fill()

  // Landing point marker (only after animation completes)
  if (tracerProgress >= 1) {
    ctx.beginPath()
    ctx.arc(lx, ly, Math.max(3, width / 400), 0, Math.PI * 2)
    ctx.fillStyle = 'rgba(200, 169, 110, 0.9)'
    ctx.fill()
  }

  ctx.restore()
}

/** Approximate length of a quadratic bezier */
function approximateQuadLength(
  x0: number, y0: number,
  cx: number, cy: number,
  x1: number, y1: number,
): number {
  const steps = 20
  let len = 0
  let px = x0, py = y0
  for (let i = 1; i <= steps; i++) {
    const t = i / steps
    const nx = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * cx + t ** 2 * x1
    const ny = (1 - t) ** 2 * y0 + 2 * (1 - t) * t * cy + t ** 2 * y1
    len += Math.hypot(nx - px, ny - py)
    px = nx
    py = ny
  }
  return len
}

/** Helper to draw a rounded rectangle */
function roundRect(
  ctx: CanvasRenderingContext2D,
  x: number, y: number,
  w: number, h: number,
  r: number,
) {
  ctx.beginPath()
  ctx.moveTo(x + r, y)
  ctx.lineTo(x + w - r, y)
  ctx.arcTo(x + w, y, x + w, y + r, r)
  ctx.lineTo(x + w, y + h - r)
  ctx.arcTo(x + w, y + h, x + w - r, y + h, r)
  ctx.lineTo(x + r, y + h)
  ctx.arcTo(x, y + h, x, y + h - r, r)
  ctx.lineTo(x, y + r)
  ctx.arcTo(x, y, x + r, y, r)
  ctx.closePath()
}
