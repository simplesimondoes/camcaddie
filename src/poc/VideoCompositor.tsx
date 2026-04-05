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
 * Draw broadcast-style golf overlay graphics.
 *
 * Design direction: a blend of The Open Championship's dark/premium feel
 * with LIV Golf's bold modern energy. Dark charcoal backgrounds, vibrant
 * accent colours, score colour-coding (red over par, green under par),
 * bold typography.
 *
 * Three overlay elements:
 * 1. Lower-third player bar (bottom-left) — player name, position, score
 * 2. Leaderboard (top-right) — compact 3-player mini leaderboard
 * 3. Hole info badge (top-left) — hole number, par, yardage
 */
export function drawGolfOverlay(
  ctx: CanvasRenderingContext2D,
  width: number,
  height: number,
) {
  const s = width / 1920 // Scale relative to 1080p

  // Palette — The Open dark + LIV accent energy
  const COL = {
    bgDark: '#0f1923',       // Deep navy/charcoal
    bgMid: '#1a2633',        // Slightly lighter panel
    accent: '#c8ff00',       // LIV-inspired chartreuse
    accentGold: '#d4a843',   // Open-inspired gold
    white: '#ffffff',
    whiteDim: 'rgba(255,255,255,0.6)',
    red: '#ff4d4d',          // Over par
    green: '#00d26a',        // Under par
    divider: 'rgba(255,255,255,0.08)',
  }

  ctx.save()

  // ──────────────────────────────────────
  // 1. HOLE INFO BADGE (top-left)
  // ──────────────────────────────────────
  {
    const hx = 24 * s
    const hy = 24 * s
    const holeNumW = 64 * s
    const infoW = 140 * s
    const hH = 48 * s

    // Hole number block (accent background)
    ctx.fillStyle = COL.accent
    roundRect(ctx, hx, hy, holeNumW, hH, 6 * s)
    ctx.fill()

    // Hole number text
    ctx.fillStyle = COL.bgDark
    ctx.font = `800 ${26 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillText('7', hx + holeNumW / 2, hy + hH / 2 + 1 * s)

    // Info panel (dark background)
    ctx.globalAlpha = 0.9
    ctx.fillStyle = COL.bgDark
    roundRect(ctx, hx + holeNumW + 3 * s, hy, infoW, hH, 6 * s)
    ctx.fill()
    ctx.globalAlpha = 1

    // Par and yardage
    ctx.fillStyle = COL.white
    ctx.font = `700 ${14 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'left'
    ctx.textBaseline = 'middle'
    ctx.fillText('PAR 4', hx + holeNumW + 14 * s, hy + hH / 2 - 8 * s)

    ctx.fillStyle = COL.whiteDim
    ctx.font = `500 ${12 * s}px 'DM Sans', sans-serif`
    ctx.fillText('385 YDS', hx + holeNumW + 14 * s, hy + hH / 2 + 10 * s)
  }

  // ──────────────────────────────────────
  // 2. MINI LEADERBOARD (top-right)
  // ──────────────────────────────────────
  {
    const lbW = 220 * s
    const rowH = 34 * s
    const headerH = 28 * s
    const rows = [
      { pos: 1, name: 'SIMON', score: '-2', scoreCol: COL.green, movement: '▲' },
      { pos: 2, name: 'JAMES', score: 'E', scoreCol: COL.white, movement: '' },
      { pos: 3, name: 'DAVE', score: '+3', scoreCol: COL.red, movement: '▼' },
    ]
    const lbH = headerH + rows.length * rowH
    const lbX = width - lbW - 24 * s
    const lbY = 24 * s

    // Background
    ctx.globalAlpha = 0.92
    ctx.fillStyle = COL.bgDark
    roundRect(ctx, lbX, lbY, lbW, lbH, 6 * s)
    ctx.fill()
    ctx.globalAlpha = 1

    // Header bar
    ctx.fillStyle = COL.accent
    roundRectTop(ctx, lbX, lbY, lbW, headerH, 6 * s)
    ctx.fill()

    ctx.fillStyle = COL.bgDark
    ctx.font = `800 ${11 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillText('LEADERBOARD', lbX + lbW / 2, lbY + headerH / 2 + 1 * s)

    // Rows
    rows.forEach((row, i) => {
      const ry = lbY + headerH + i * rowH

      // Row divider
      if (i > 0) {
        ctx.fillStyle = COL.divider
        ctx.fillRect(lbX + 8 * s, ry, lbW - 16 * s, 1)
      }

      // Position number
      ctx.fillStyle = COL.accent
      ctx.font = `800 ${16 * s}px 'DM Sans', sans-serif`
      ctx.textAlign = 'left'
      ctx.textBaseline = 'middle'
      ctx.fillText(String(row.pos), lbX + 12 * s, ry + rowH / 2)

      // Player name
      ctx.fillStyle = COL.white
      ctx.font = `600 ${13 * s}px 'DM Sans', sans-serif`
      ctx.fillText(row.name, lbX + 36 * s, ry + rowH / 2)

      // Movement arrow
      if (row.movement) {
        ctx.fillStyle = row.movement === '▲' ? COL.green : COL.red
        ctx.font = `${10 * s}px 'DM Sans', sans-serif`
        ctx.textAlign = 'right'
        ctx.fillText(row.movement, lbX + lbW - 44 * s, ry + rowH / 2)
      }

      // Score
      ctx.fillStyle = row.scoreCol
      ctx.font = `700 ${14 * s}px 'DM Sans', sans-serif`
      ctx.textAlign = 'right'
      ctx.fillText(row.score, lbX + lbW - 14 * s, ry + rowH / 2)
    })
  }

  // ──────────────────────────────────────
  // 3. LOWER THIRD — PLAYER BAR (bottom-left)
  // ──────────────────────────────────────
  {
    const barH = 52 * s
    const barW = 340 * s
    const bx = 24 * s
    const by = height - barH - 32 * s

    // Dark background bar
    ctx.globalAlpha = 0.92
    ctx.fillStyle = COL.bgDark
    roundRect(ctx, bx, by, barW, barH, 6 * s)
    ctx.fill()
    ctx.globalAlpha = 1

    // Position badge (accent)
    const badgeW = 44 * s
    ctx.fillStyle = COL.accent
    roundRectLeft(ctx, bx, by, badgeW, barH, 6 * s)
    ctx.fill()

    // Position number
    ctx.fillStyle = COL.bgDark
    ctx.font = `800 ${22 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillText('1', bx + badgeW / 2, by + barH / 2 + 1 * s)

    // Player name
    ctx.fillStyle = COL.white
    ctx.font = `700 ${18 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'left'
    ctx.textBaseline = 'middle'
    ctx.fillText('SIMON', bx + badgeW + 14 * s, by + barH / 2)

    // Round indicators (like LIV's 1 2 3 4 dots)
    const dotStartX = bx + badgeW + 110 * s
    for (let r = 1; r <= 4; r++) {
      const dx = dotStartX + (r - 1) * 22 * s
      const dy = by + barH / 2
      ctx.beginPath()
      ctx.arc(dx, dy, 8 * s, 0, Math.PI * 2)
      ctx.fillStyle = r <= 2 ? COL.accent : 'rgba(255,255,255,0.15)'
      ctx.fill()
      ctx.fillStyle = r <= 2 ? COL.bgDark : COL.whiteDim
      ctx.font = `700 ${9 * s}px 'DM Sans', sans-serif`
      ctx.textAlign = 'center'
      ctx.textBaseline = 'middle'
      ctx.fillText(String(r), dx, dy + 0.5 * s)
    }

    // Score badge (right side)
    const scoreBadgeW = 56 * s
    const scoreBadgeX = bx + barW - scoreBadgeW
    ctx.fillStyle = COL.green
    roundRectRight(ctx, scoreBadgeX, by, scoreBadgeW, barH, 6 * s)
    ctx.fill()

    ctx.fillStyle = COL.bgDark
    ctx.font = `800 ${20 * s}px 'DM Sans', sans-serif`
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillText('-2', scoreBadgeX + scoreBadgeW / 2, by + barH / 2 + 1 * s)
  }

  // Cam Caddie watermark (bottom-right, subtle)
  ctx.textAlign = 'right'
  ctx.textBaseline = 'bottom'
  ctx.globalAlpha = 0.3
  ctx.fillStyle = '#ffffff'
  ctx.font = `500 ${10 * s}px 'DM Sans', sans-serif`
  ctx.fillText('CAM CADDIE', width - 24 * s, height - 12 * s)
  ctx.globalAlpha = 1

  ctx.restore()
}

/**
 * Draw the animated tracer arc between impact and landing points.
 *
 * Updated to match the broadcast overlay style — uses the accent chartreuse
 * colour for the tracer with a glowing trail effect.
 */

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

  const accentColor = '#c8ff00' // Chartreuse accent matching overlay style

  // Outer glow trail
  ctx.strokeStyle = 'rgba(200, 255, 0, 0.12)'
  ctx.lineWidth = Math.max(10, width / 120)
  ctx.setLineDash([arcLen * tracerProgress, arcLen])
  ctx.beginPath()
  ctx.moveTo(ix, iy)
  ctx.quadraticCurveTo(midX, cpY, lx, ly)
  ctx.stroke()

  // Mid trail
  ctx.strokeStyle = 'rgba(200, 255, 0, 0.3)'
  ctx.lineWidth = Math.max(4, width / 350)
  ctx.setLineDash([arcLen * tracerProgress, arcLen])
  ctx.beginPath()
  ctx.moveTo(ix, iy)
  ctx.quadraticCurveTo(midX, cpY, lx, ly)
  ctx.stroke()

  // Core tracer line (bright)
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.95)'
  ctx.lineWidth = Math.max(2.5, width / 600)
  ctx.setLineDash([arcLen * tracerProgress, arcLen])
  ctx.shadowColor = accentColor
  ctx.shadowBlur = 12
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

    // Outer glow
    ctx.beginPath()
    ctx.arc(bx, by, Math.max(8, width / 180), 0, Math.PI * 2)
    ctx.fillStyle = 'rgba(200, 255, 0, 0.25)'
    ctx.fill()

    // Ball dot
    ctx.beginPath()
    ctx.arc(bx, by, Math.max(4, width / 350), 0, Math.PI * 2)
    ctx.fillStyle = 'white'
    ctx.shadowColor = accentColor
    ctx.shadowBlur = 16
    ctx.fill()
    ctx.shadowBlur = 0
  }

  // Impact point marker
  ctx.beginPath()
  ctx.arc(ix, iy, Math.max(5, width / 320), 0, Math.PI * 2)
  ctx.fillStyle = accentColor
  ctx.shadowColor = accentColor
  ctx.shadowBlur = 8
  ctx.fill()
  ctx.shadowBlur = 0

  // Landing point marker (only after animation completes)
  if (tracerProgress >= 1) {
    ctx.beginPath()
    ctx.arc(lx, ly, Math.max(5, width / 320), 0, Math.PI * 2)
    ctx.fillStyle = accentColor
    ctx.shadowColor = accentColor
    ctx.shadowBlur = 8
    ctx.fill()
    ctx.shadowBlur = 0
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

/** Rounded rectangle — all corners */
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

/** Rounded rectangle — top corners only */
function roundRectTop(
  ctx: CanvasRenderingContext2D,
  x: number, y: number,
  w: number, h: number,
  r: number,
) {
  ctx.beginPath()
  ctx.moveTo(x + r, y)
  ctx.lineTo(x + w - r, y)
  ctx.arcTo(x + w, y, x + w, y + r, r)
  ctx.lineTo(x + w, y + h)
  ctx.lineTo(x, y + h)
  ctx.lineTo(x, y + r)
  ctx.arcTo(x, y, x + r, y, r)
  ctx.closePath()
}

/** Rounded rectangle — left corners only */
function roundRectLeft(
  ctx: CanvasRenderingContext2D,
  x: number, y: number,
  w: number, h: number,
  r: number,
) {
  ctx.beginPath()
  ctx.moveTo(x + r, y)
  ctx.lineTo(x + w, y)
  ctx.lineTo(x + w, y + h)
  ctx.lineTo(x + r, y + h)
  ctx.arcTo(x, y + h, x, y + h - r, r)
  ctx.lineTo(x, y + r)
  ctx.arcTo(x, y, x + r, y, r)
  ctx.closePath()
}

/** Rounded rectangle — right corners only */
function roundRectRight(
  ctx: CanvasRenderingContext2D,
  x: number, y: number,
  w: number, h: number,
  r: number,
) {
  ctx.beginPath()
  ctx.moveTo(x, y)
  ctx.lineTo(x + w - r, y)
  ctx.arcTo(x + w, y, x + w, y + r, r)
  ctx.lineTo(x + w, y + h - r)
  ctx.arcTo(x + w, y + h, x + w - r, y + h, r)
  ctx.lineTo(x, y + h)
  ctx.closePath()
}
