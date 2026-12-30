#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
F=.build/fixtures
mkdir -p "$F"/{direct/segments,empty,worker/merged/change01,worker/segments/change01,edge,short,with-audio,stretched}
video=(ffmpeg -v error -threads 3 -nostdin -y)
master="$F/base.mp4"
"${video[@]}" -f lavfi -i "testsrc2=duration=5:rate=30:size=480x270" \
   -f lavfi -i "anoisesrc=d=5:r=48000:s=53:a=0.16,volume='0.8+0.56*sin(4.1*t*t)+0.16*sin(21*t)':eval=frame" \
   -threads:v 3 -c:v libx264 -g 30 -keyint_min 30 -sc_threshold 0 -c:a aac -b:a 112k "$master"
"${video[@]}" -i "$master" -an -c:v copy "$F/silent.mp4"
"${video[@]}" -i "$master" -map 0:v -c:v copy -an -f segment -reset_timestamps 1 -segment_time 1 -segment_start_number 1 "$F/edge/%04d.mp4"
"${video[@]}" -i "$master" -map 0:v:0 -map 0:a:0 -c copy -f segment -reset_timestamps 1 -segment_time 1 -segment_start_number 1 "$F/with-audio/%04d.mp4"
mkdir -p "$F/muted-cut"
cp "$F"/with-audio/*.mp4 "$F/muted-cut/"
"${video[@]}" -i "$F/with-audio/0002.mp4" -c:v copy -af volume=0 -c:a aac "$F/muted-cut/0002.mp4"
"${video[@]}" -i "$master" -vf 'setpts=PTS+if(gte(N\,60)\,0.04/TB\,0)' -fps_mode vfr -c:a copy -threads:v 3 "$F/vfr.mp4"
"${video[@]}" -display_rotation 90 -i "$master" -c copy "$F/rotation.mp4"
"${video[@]}" -i "$master" -vf 'select=not(eq(n\,31)),setpts=N/30/TB' -fps_mode passthrough -c:a copy -threads:v 3 "$F/lost.mp4"
"${video[@]}" -i "$master" -vf 'drawbox=0:0:iw:ih:white:fill:enable=eq(n\,40)' -c:a copy -threads:v 3 "$F/flash.mp4"
"${video[@]}" -i "$master" -c:v libx265 -threads:v 2 -x265-params log-level=error:pools=2 -tag:v hvc1 -pix_fmt yuv420p10le -c:a copy "$F/hvc1.mp4"
"${video[@]}" -i "$F/hvc1.mp4" -tag:v hev1 -c copy "$F/hev1.mp4"
"${video[@]}" -i "$master" -vf "drawbox=20:20:60:40:red:fill" -c:a copy -threads:v 3 "$F/wm.mp4"
"${video[@]}" -i "$master" -af "volume=enable='between(t,1.25,1.8)':volume=0" -c:v copy -c:a aac "$F/muted.mp4"
"${video[@]}" -i "$master" -af 'adelay=180:all=1,atrim=end=5' -c:v copy -c:a aac "$F/delay.mp4"
"${video[@]}" -i "$master" -af 'atrim=start=0.24,asetpts=PTS-STARTPTS,apad=whole_dur=5' -c:v copy -c:a aac "$F/early.mp4"
"${video[@]}" -i "$master" -af 'atrim=end=4.625' -c:v copy -c:a aac "$F/tail.mp4"
"${video[@]}" -i "$master" -c copy -movflags +faststart "$F/remux.mp4"
"${video[@]}" -i "$master" -vf 'scale=320x180' -c:a copy -threads:v 3 "$F/small.mp4"
"${video[@]}" -i "$master" -c:v libx264 -preset veryfast -crf 23 -threads:v 3 -c:a aac -b:a 96k "$F/normal.mp4"
"${video[@]}" -i "$master" -an -threads:v 3 -c:v libx264 -g 30 -bf 0 -keyint_min 30 -sc_threshold 0 "$F/direct/merged.mp4"
"${video[@]}" -i "$F/direct/merged.mp4" -c copy -f segment -reset_timestamps 1 -segment_time 1 -segment_start_number 1 "$F/direct/segments/%04d.mp4"
# Four AAC packets have an extra 1024 samples of presentation time. The payload is copied unmodified into each cut.
"${video[@]}" -i "$F/direct/merged.mp4" -f lavfi -i 'anoisesrc=d=4.91466667:r=48000:s=239:a=0.17,asetpts=PTS+1024*floor(T/1)' \
  -map 0:v:0 -map 1:a:0 -c:v copy -c:a aac "$F/packet-pts.mp4"
"${video[@]}" -i "$F/packet-pts.mp4" -c copy -f segment -reset_timestamps 1 -segment_time 1 -segment_start_number 1 "$F/stretched/%04d.mp4"
cp "$F/direct/merged.mp4" "$F/worker/merged/change01/merged.mp4"
cp "$F"/direct/segments/*.mp4 "$F/worker/segments/change01/"
cp "$F/direct/segments/0001.mp4" "$F/short/2.mp4"
cp "$F/direct/segments/0003.mp4" "$F/short/10.mp4"
printf 'not a video\n' > "$F/invalid.mp4"
: > "$F/zero.mp4"
head -c 8192 "$F/base.mp4" > "$F/broken.mp4"
