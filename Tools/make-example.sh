#!/bin/bash
# Developer-only fixture generator. The app does not launch command line programs.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build Resources/Example
A="Resources/Example/越岭 · 原片.mp4"
B="Resources/Example/越岭 · 交付版.mp4"
ffmpeg=(ffmpeg -hide_banner -loglevel error -y)
Tools/render-scene.sh | "${ffmpeg[@]}" -f rawvideo -pixel_format rgba -video_size 1280x720 -framerate 24 -i pipe:0 \
  -f lavfi -i "anoisesrc=c=pink:d=12:r=48000:s=385:a=0.65,highpass=f=55,lowpass=f=1300,volume='0.27+0.11*sin(t*2)+0.09*cos(t*4.7)':eval=frame,afade=t=in:d=0.30,afade=t=out:st=11.95:d=0.05" \
  -vf 'scale=out_color_matrix=bt709,format=yuv420p' -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
  -c:v libx264 -crf 16 -preset fast -g 24 -keyint_min 24 -sc_threshold 0 -c:a aac -b:a 96k -movflags +faststart "$A"
# With zero-based indices, B[136...207] is A[142...213].
# Extend the last image by six frames and leave B's audio track 320 ms short.
"${ffmpeg[@]}" -i "$A" -filter_complex \
 '[0:v]split=3[i][j][k];[i]trim=end_frame=136,setpts=PTS-STARTPTS[x];[j]trim=start_frame=142:end_frame=214,setpts=PTS-STARTPTS,tpad=stop_mode=clone:stop=6[y];[k]trim=start_frame=214,setpts=PTS-STARTPTS[z];[x][y][z]concat=n=3:v=1:a=0,setpts=N/24/TB[v];[0:a]atrim=end=11.68[a]' \
  -map '[v]' -map '[a]' -r 24 -c:v libx264 -crf 20 -preset fast -g 24 -c:a aac -b:a 96k -movflags +faststart "$B"
for f in "$A" "$B"; do
  ffprobe -v error -show_entries stream=codec_name,duration,nb_frames -of csv "$f"
done
