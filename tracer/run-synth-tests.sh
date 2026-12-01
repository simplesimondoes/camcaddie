#!/bin/zsh
# Generates synthetic shots with known answers and scores the tracer on each,
# first fully automatic, then with the landing point confirmed (as a user would).
set -e
cd "$(dirname "$0")"
swift build -c release 2>&1 | grep -E "error|Build complete" || true
B=.build/release/camtrace
mkdir -p out
typeset -A SHOTS
SHOTS=(
  driver       "--speed 62 --launch 13 --azimuth 1.5 --lift 0.0033 --curve -0.0006"
  driver-slice "--speed 65 --launch 11 --azimuth -2 --lift 0.0030 --curve 0.0012 --seed 11"
  seven-iron   "--speed 50 --launch 19 --azimuth 0.5 --lift 0.0042 --curve 0.0004 --seed 23"
  wedge        "--speed 36 --launch 30 --azimuth -1 --lift 0.0050 --curve 0 --seed 31"
)
for name in driver driver-slice seven-iron wedge; do
  echo "=================== $name"
  $B synth out/$name.mov --truth out/$name.truth.json ${=SHOTS[$name]}
  echo "--- automatic"
  $B trace out/$name.mov --truth out/$name.truth.json | grep -E "^camera|^shot|^result|^track|tracked:|whole|apex|address"
  echo "--- landing confirmed"
  $B trace out/$name.mov --truth out/$name.truth.json --landing truth --out out/$name.traced.mp4 --poster out/$name.png --json out/$name.json | grep -E "^result|whole|apex"
done
