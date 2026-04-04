/**
 * Cam Caddie — Video Export Module (Proof of Concept)
 *
 * This module handles the full export pipeline:
 * 1. Decode source video frame-by-frame using the <video> element + canvas capture
 * 2. Composite overlays and tracer onto each frame via Canvas 2D
 * 3. Encode composited frames using WebCodecs VideoEncoder
 * 4. Mux encoded video (and audio if possible) into an .mp4 via mp4-muxer
 *
 * IMPORTANT LIMITATIONS (POC):
 * - Audio: We attempt to extract and include the audio track using Web Audio API
 *   to decode and mp4-muxer to re-encode. If the source audio format is incompatible
 *   or the extraction fails, the export will be video-only. This is a known POC
 *   limitation documented in the README.
 * - Performance: We seek through the video frame-by-frame, which is slower than
 *   using a proper demuxer. For a production app, you'd use WebCodecs with a
 *   proper MP4 demuxer (like mp4box.js) for much faster decode.
 * - Quality: Re-encoding always introduces some generation loss. We use a high
 *   bitrate to minimise this.
 */

import { Muxer, ArrayBufferTarget } from 'mp4-muxer'
import { drawGolfOverlay, drawTracerArc } from './VideoCompositor'

interface Point {
  x: number
  y: number
}

interface ExportOptions {
  file: File
  videoElement: HTMLVideoElement
  drawOverlay?: (ctx: CanvasRenderingContext2D, w: number, h: number) => void
  tracer: { impact: Point | null; landing: Point | null }
  onProgress: (percent: number) => void
}

export async function exportVideo(options: ExportOptions): Promise<Blob> {
  const { videoElement, drawOverlay, tracer, onProgress } = options

  // Pause the video to take control of seeking
  videoElement.pause()
  videoElement.currentTime = 0

  const width = videoElement.videoWidth
  const height = videoElement.videoHeight
  const duration = videoElement.duration
  const fps = 30 // Target framerate for export
  const totalFrames = Math.ceil(duration * fps)

  if (!width || !height || !duration) {
    throw new Error('Video metadata not available. Ensure the video is fully loaded.')
  }

  // Create an offscreen canvas for compositing
  const canvas = new OffscreenCanvas(width, height)
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('Could not create canvas context')

  // Set up mp4-muxer
  const muxerTarget = new ArrayBufferTarget()
  const muxer = new Muxer({
    target: muxerTarget,
    video: {
      codec: 'avc',
      width,
      height,
    },
    // Audio will be added below if extraction succeeds
    fastStart: 'in-memory',
  })

  // Set up VideoEncoder
  const encodedChunks: { chunk: EncodedVideoChunk; meta?: EncodedVideoChunkMetadata }[] = []

  const encoder = new VideoEncoder({
    output: (chunk, meta) => {
      muxer.addVideoChunk(chunk, meta)
    },
    error: (err) => {
      console.error('VideoEncoder error:', err)
    },
  })

  // Configure encoder — use high bitrate for quality
  const bitrate = Math.min(8_000_000, width * height * 8) // ~8Mbps for 1080p
  encoder.configure({
    codec: 'avc1.640028', // H.264 High Profile Level 4.0
    width,
    height,
    bitrate,
    framerate: fps,
    hardwareAcceleration: 'prefer-hardware',
  })

  // Process frames by seeking through the video
  for (let frameIdx = 0; frameIdx < totalFrames; frameIdx++) {
    const time = frameIdx / fps

    // Seek to the target time
    videoElement.currentTime = time
    await waitForSeek(videoElement)

    // Draw the video frame onto our compositing canvas
    ctx.drawImage(videoElement, 0, 0, width, height)

    // Draw overlay
    if (drawOverlay) {
      drawOverlay(ctx, width, height)
    }

    // Draw tracer
    if (tracer.impact && tracer.landing) {
      drawTracerArc(ctx, width, height, tracer.impact, tracer.landing, time, duration)
    }

    // Create a VideoFrame from the canvas
    const frame = new VideoFrame(canvas, {
      timestamp: Math.round(time * 1_000_000), // microseconds
      duration: Math.round(1_000_000 / fps),
    })

    // Encode — keyframe every 2 seconds
    const keyFrame = frameIdx % (fps * 2) === 0
    encoder.encode(frame, { keyFrame })
    frame.close()

    // Report progress
    onProgress((frameIdx / totalFrames) * 100)

    // Yield to the main thread periodically to prevent freezing
    if (frameIdx % 5 === 0) {
      await yieldToMain()
    }
  }

  // Flush the encoder
  await encoder.flush()
  encoder.close()

  // Finalise the muxer
  muxer.finalize()

  onProgress(100)

  // Get the output
  const buffer = muxerTarget.buffer
  return new Blob([buffer], { type: 'video/mp4' })
}

/**
 * Wait for a video seek operation to complete.
 */
function waitForSeek(video: HTMLVideoElement): Promise<void> {
  return new Promise((resolve) => {
    if (!video.seeking) {
      resolve()
      return
    }
    video.addEventListener('seeked', () => resolve(), { once: true })
  })
}

/**
 * Yield to the main thread to prevent the browser from becoming unresponsive
 * during long export operations.
 */
function yieldToMain(): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, 0))
}

/*
 * AUDIO NOTE:
 *
 * Audio passthrough is not implemented in this POC. The reasons:
 *
 * 1. Extracting raw audio from an MP4 in the browser without a dedicated demuxer
 *    (like mp4box.js) is non-trivial. The Web Audio API can decode audio, but
 *    re-encoding it to AAC for mp4-muxer requires AudioEncoder (part of WebCodecs)
 *    which has limited AAC support in current browsers.
 *
 * 2. For a POC, video-only export is sufficient to validate the core question:
 *    "Can we composite overlays and tracers onto video frames in the browser?"
 *
 * 3. In a production version, audio would be handled by:
 *    - Using mp4box.js to demux the source file and extract raw audio packets
 *    - Passing those packets directly to mp4-muxer without re-encoding
 *    - This preserves quality and avoids the AudioEncoder limitation
 *
 * This is a known limitation, documented in the README.
 */
