#!/bin/zsh
# Runs the tracer over a folder of real clips and writes, per clip, the analysis
# JSON, a log, and a still one second after impact with the result drawn on.
# Usage: ./run-real.sh <output-dir> clip1 clip2 ...
cd "$(dirname "$0")"
B=.build/release/camtrace
OUT=$1; shift
mkdir -p $OUT
for f in "$@"; do
  n=$(basename "$f"); n=${n%.*}; n=${n[1,40]}
  echo "=================== $n"
  $B trace "$f" --json $OUT/$n.json > $OUT/$n.log 2>&1
  cat $OUT/$n.log | grep -E "^candidate|^impact|^video|^resting|^camera|^shot|^result|^track|^address|^error" | cut -c1-260
  if [ -f $OUT/$n.json ]; then
    t=$(python3 -c "import json;print(json.load(open('$OUT/$n.json'))['impact']['time']+1.0)")
    $B still "$f" --at $t --json $OUT/$n.json --out $OUT/$n.jpg
  fi
done
