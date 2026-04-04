# Cam Caddie — Proof of Concept

A proof-of-concept prototype for **Cam Caddie**, a golf-specific video workflow tool within the Chip Putt Putt / Caddie product family.

This is **not a production app**. It combines a marketing landing page, a product concept shell, and a narrow technical proof of concept to validate core assumptions.

## What's here

| Route | What it is | Real or mocked? |
|---|---|---|
| `/` | Marketing landing page | Real — static marketing content |
| `/product` | Product concept shell | **Mocked** — clickable screens showing the future app vision. No real functionality. |
| `/poc` | Technical proof of concept | **Real** — actual video import, canvas compositing, tracer rendering, and WebCodecs export |

## Running locally

```bash
cd ~/Projects/cam-caddie-poc
npm install
npm run dev
```

Opens in your browser at `http://localhost:5173`.

**Required browser:** Desktop Chrome 94+ on macOS. The technical POC uses the WebCodecs API which is not available in all browsers.

## Technical POC — How it works

The POC page (`/poc`) validates whether on-device video compositing is viable in the browser.

### What it does

1. **Video import** — User selects a local video file via file picker
2. **Canvas preview** — Video plays through a `<canvas>` element with overlays composited in real-time via `requestAnimationFrame`
3. **Golf overlay** — A hardcoded scorecard graphic (hole info, player names, scores) is rendered onto each frame using Canvas 2D
4. **Semi-automatic tracer** — User clicks two points (impact and landing) on the video. A quadratic bezier arc is animated progressively between those points during playback
5. **Export** — Composited video is exported as a downloadable `.mp4` file using WebCodecs (VideoEncoder) + mp4-muxer, entirely on-device

### How export works

1. The video `<video>` element is seeked frame-by-frame at 30fps intervals
2. Each frame is drawn onto an `OffscreenCanvas`
3. Overlays and tracer are composited onto the frame using Canvas 2D
4. The composited frame is wrapped in a `VideoFrame` and passed to `VideoEncoder`
5. Encoded H.264 chunks are fed to `mp4-muxer`
6. The muxer produces a final `.mp4` buffer which is offered as a download

### Current limitations

| Limitation | Detail |
|---|---|
| **No audio** | The exported video is video-only. Audio passthrough requires a dedicated MP4 demuxer (like mp4box.js) to extract raw audio packets, which is beyond POC scope. Documented in `src/poc/exporter.ts`. |
| **Slow export** | Export uses `<video>` element seeking which is significantly slower than proper demuxing. A production version would use mp4box.js + WebCodecs for proper frame-accurate decode. |
| **Chrome only** | WebCodecs API is required. Safari and Firefox have limited or no support. |
| **Re-encoding quality** | Frames are re-encoded at ~8Mbps H.264 High Profile. Some generation loss is unavoidable. Visual quality should be acceptable for most source material. |
| **Memory** | Large/long videos (4K, >5 minutes) may cause high memory usage. The POC is designed for short clips (30–120 seconds). |
| **Tracer timing** | The tracer animates between 5% and 45% of the video timeline. This is hardcoded for the POC. In the real product, timing would be tied to specific frames. |

### What should be tested manually

After running the dev server:

1. **Import** — Select an .mp4 file (1080p, 30–60 seconds recommended)
2. **Preview** — Play the video and confirm the scorecard overlay renders in the top-right
3. **Tracer** — Click two points on the video (e.g., bottom-left for impact, right-center for landing), then play to see the animated arc
4. **Export** — Click "Export Composited Video" and confirm:
   - A progress bar appears and advances
   - A `.mp4` file downloads
   - The downloaded video contains the overlay and tracer baked in
   - Visual quality is acceptable
5. **Measure** — Note the export time for your clip length and resolution

### What success looks like

- 60-second 1080p clip exports in under 60 seconds
- Overlay is visible and correctly positioned in the export
- Tracer arc is smooth in the export
- No visible quality degradation beyond normal re-encoding artifacts

### What failure looks like

- Export takes more than 3 minutes for a 60-second clip
- Browser crashes or runs out of memory
- Overlay/tracer missing from the exported file
- Severe visual artifacts or frame drops

## Tech stack

- **Vite** — Build tool and dev server
- **React + TypeScript** — UI
- **Canvas 2D** — Overlay and tracer rendering
- **WebCodecs API** — Hardware-accelerated video encoding
- **mp4-muxer** — MP4 container packaging

## Project structure

```
src/
  main.tsx              — App entry, routing
  index.css             — Design tokens, global styles
  components/
    Layout.tsx          — Nav and layout shell
    Layout.css
  pages/
    LandingPage.tsx     — Marketing landing page
    LandingPage.css
    ProductPage.tsx     — Mocked product concept shell
    ProductPage.css
    PocPage.tsx         — Technical POC wrapper
    PocPage.css
  poc/
    VideoCompositor.tsx — Core POC component (preview, interaction, overlay/tracer drawing)
    VideoCompositor.css
    exporter.ts         — WebCodecs export pipeline
```

## What this is NOT

- Not a production app
- Not an MVP
- Not a backend
- No authentication, database, or cloud services
- No mobile support (desktop Chrome only)
- No persistence beyond the browser session
