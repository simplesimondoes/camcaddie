# camtrace: shot tracer engine prototype

A command-line prototype of the Cam Caddie tracer. It takes a clip of one golf
shot filmed from a fixed camera behind the player and burns in a tracer that
follows the real ball. Written in Swift on AVFoundation, the same frameworks an
iPhone app would use, so the engine carries over.

## How it works

1. **Impact from audio.** The strike is the sharpest broadband onset in the audio track.
2. **Ball tracking.** Frames after impact are compared with a still frame from the
   top of the backswing. Small blobs are linked into the one chain that behaves like
   a launched ball: it rises, fades smoothly in speed and size, and never turns a corner.
3. **Camera geometry.** The ball's apparent size at address gives the distance to the
   lens; the horizon row gives the pitch.
4. **Ball-flight fit.** Launch speed, launch angle, direction, lift and curve are fitted
   to the tracked points with a drag-and-lift flight model, then flown to the ground.
5. **Confirm.** An optional confirmed landing point refines the fit.
6. **Render.** The tracer is drawn frame by frame with the tip on the ball's position
   at that instant. Original audio is copied across untouched.

## Usage

```bash
swift build -c release
.build/release/camtrace trace clip.mov --out traced.mp4 --json analysis.json --poster frame.png
```

Options: `--horizon 0..1` (horizon row as a fraction of height; auto-detected otherwise),
`--landing x,y` (confirmed landing point, fractions of width and height), `--fov deg`
(horizontal field of view, default 40 for an iPhone main camera in portrait),
`--distance m` (camera distance if the ball at address cannot be measured),
`--impact s` (if the clip has no audio), `--vision` (compare with Apple's trajectory
detector), `--debug` (draw tracked detections).

## Testing

`./run-synth-tests.sh` generates synthetic clips with a known answer (driver, slice,
7-iron, wedge) and scores the tracer against them. The synthetic ball is flown with a
different drag and lift model from the one the tracer fits, so the test is not circular.

**The synthetic clips are not real footage.** They have no camera shake, wind-blown
trees, moving clouds, exposure changes or other people. Results on them show the
pipeline and the maths are sound; they do not show how often real shots trace cleanly.

## What a real clip needs

- Phone on a tripod or bag clip, behind the player, looking down the target line.
- The ball visible at address, and about half a second of stillness before the swing.
- 60 fps or more, with sound.
- One shot per clip.
