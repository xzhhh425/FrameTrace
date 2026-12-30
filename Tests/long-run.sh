#!/bin/bash
# Optional integration tests. Use --hd for the 1080p demo with audio.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
tmp=$(mktemp -d "$PWD/.build/long.XXXXXX")
echo "Evidence directory $tmp"
if [ "${1:-}" = "--hd" ]; then
  root="$tmp/delivery"
  mkdir -p "$root/segments"
  ffmpeg -loglevel error -nostdin -stream_loop 5 -i "Resources/Example/越岭 · 原片.mp4" \
    -vf 'fps=30,scale=1920:1080' -c:v libx264 -threads:v 3 -preset veryfast -crf 21 -bf 0 -g 300 -keyint_min 300 \
    -sc_threshold 0 -af 'asetpts=N/SR/TB,atrim=end=60' -c:a aac -b:a 128k -t 60 "$root/merged.mp4"
  ffmpeg -loglevel error -nostdin -i "$root/merged.mp4" -c copy -f segment -reset_timestamps 1 \
    -segment_time 10 -segment_start_number 1 -avoid_negative_ts disabled -segment_format_options avoid_negative_ts=disabled \
    "$root/segments/%04d.mp4"
elif [ "$#" -eq 1 ]; then
  # Reuse an existing 45,000-frame test delivery without rewriting anything in it.
  root="$1"
else
  root="$tmp/video_concat"
  a="$root/merged/change01-20261230-000000"
  b="$root/segments/change01-20261230-000000"
  mkdir -p "$a" "$b"
  ffmpeg -loglevel error -nostdin -f lavfi -i 'testsrc2=duration=60:rate=30:size=320x180' -an \
    -c:v libx264 -crf 22 -threads:v 3 -preset veryfast -bf 0 -g 300 -sc_threshold 0 -keyint_min 300 "$tmp/sample.mp4"
  ffmpeg -loglevel error -nostdin -stream_loop 24 -i "$tmp/sample.mp4" -c copy -movflags +faststart "$a/merged.mp4"
  ffmpeg -loglevel error -nostdin -i "$a/merged.mp4" -c copy -f segment -reset_timestamps 1 \
    -segment_time 10 -segment_start_number 1 "$b/%04d.mp4"
fi
for n in 1 2 3; do
  /usr/bin/time -l ./frametrace --json --fail-on-findings "$root" --out "$tmp/r$n" > "$tmp/r$n.json" 2> "$tmp/r$n.time"
  (cd "$tmp/r$n" && shasum -a 256 -c SHA256SUMS)
  cmp "$tmp/r$n.json" <(cat "$tmp/r$n/manifest.json"; printf '\n')
  head -2 "$tmp/r$n.time"
done
cmp "$tmp/r1/frames.csv" "$tmp/r2/frames.csv"
cmp "$tmp/r1/frames.csv" "$tmp/r3/frames.csv"
python3 - "$tmp" "${1:-}" <<'PY'
import csv, json, statistics, sys
from pathlib import Path
root = Path(sys.argv[1])
hd = sys.argv[2] == '--hd'
count = 1800 if hd else 45000
elapsed, rss = [], []
for i in range(1,4):
    name = f"r{i}"
    scan = json.loads((root / f"{name}.json").read_bytes())
    assert scan["A"]["frameCount"] == scan["B"]["frameCount"] == scan["identicalPairs"] == count
    assert len(scan["B"]["files"]) == count // 300 and not scan["findings"]
    assert abs(scan["B"]["seconds"] - count / 30) < .001 and scan["ssimYMean"] == 1.0
    if hd:
        assert scan["A"]["files"][0]["height"] == 1080 and scan["A"]["files"][0]["width"] == 1920
        assert scan["A"]["audioPacketCount"] == scan["B"]["audioPacketCount"] > 2800
        assert scan["A"]["audioPacketPayloadSha256"] == scan["B"]["audioPacketPayloadSha256"]
    data = (root / f"{name}.time").read_text().splitlines()
    elapsed.append(float(data[0].split()[0]))
    rss.append(round(int(next(row for row in data if "maximum resident" in row).split()[0])/1048576,2))
with (root/"r1/frames.csv").open() as stream:
    for n, row in enumerate(csv.DictReader(stream),start=1):
        assert n == int(row["frame"])
        assert int(row["b_part"]) == (n-1)//300+1 and int(row["b_local_frame"]) == (n-1)%300+1
        assert abs(float(row["a_time_s"])-float(row["b_time_s"])) < .00001
        assert row["equal_yuv"] == "1" and float(row["ssim_y"]) == 1
    assert n == count
print(f"PASS  3 runs x {count:,} frame pairs x {count//300} segments")
print("Wall seconds",elapsed,"median",statistics.median(elapsed))
print("Process RSS MiB",rss,"median",statistics.median(rss))
PY
