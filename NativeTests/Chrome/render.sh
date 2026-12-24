#!/bin/bash
set -eu -o pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
g++ -O3 -ffast-math NativeTests/Chrome/flow.cpp -o "$tmp/flow"
"$tmp/flow" 4096 1 1 | convert -size 4096x4096 -depth 8 rgba:- -resize 1024 -strip PNG24:SequelNative/Assets.xcassets/AppIcon.appiconset/AppIcon.png
"$tmp/flow" 768 144 0 | ffmpeg -loglevel error -f rawvideo -pix_fmt rgba -s 768x768 -r 24 -i - -vf scale=384:384:flags=lanczos -pix_fmt rgba "$tmp/%03d.png"
python3 - "$tmp" <<'PY'
import pathlib,struct,sys
frames=sorted(pathlib.Path(sys.argv[1]).glob("*.png"))
assert len(frames)==144
with open("SequelNative/Flow.bin","wb") as output:
 for path in frames:
  data=path.read_bytes()
  output.write(struct.pack("<I",len(data))+data)
PY
if [ -n "$1" ];then
 "$tmp/flow" 720 144 1 | ffmpeg -y -loglevel error -f rawvideo -pix_fmt rgba -s 720x720 -r 24 -i - -pix_fmt yuv420p -vcodec libx264 -crf 15 -movflags +faststart "$1"
fi
