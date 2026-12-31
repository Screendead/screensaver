#!/bin/zsh
# Proves a fix against a bug report: shows the same moments through a build and stacks the report's own clip (top) over them
# (bottom) in one video. A flight is replayed along the camera path in state.json; a battle, a slide, powder and glass are
# made again from their seed to the same ticks (the app's --replay), and the label below says whether they came out the same.
# Usage: ./bugclip.sh "<bug report folder>" [app, default build/VoxelReverie.app] [out, default <folder>/before_after.mp4]
set -eo pipefail
rep=${1:?usage: ./bugclip.sh "<bug report folder>" [app] [out.mp4]}
app=${2:-${0:A:h}/build/VoxelReverie.app}
out=${3:-$rep/before_after.mp4}
if [[ $app -ef ${0:A:h}/build/VoxelReverie.app ]] && [[ $(make -C "${0:A:h}" -n all) == *(swift build|xcrun metal)* ]]; then
  echo "$app is from before the last change to the code, and the film would be too: make it first" >&2; exit 1
fi
tmp=$(mktemp -d)
bin="$app/Contents/MacOS/voxelreverie"
below=(-f concat -safe 0 -i "$tmp/concat.txt") label="Same camera path, this build"

scene=$(python3 -I -c 'import json, sys; s = json.load(open(sys.argv[1])); print(s.get("scene", "flight"), s["clip"]["width"], s["clip"]["height"])' "$rep/state.json")
w=${${=scene}[2]} h=${${=scene}[3]} scene=${${=scene}[1]}
if [[ $scene != flight ]]; then
# A build without --replay would ignore it and run as the live saver.
grep -q "of them black, for a moment" "$bin" || { echo "$app is from before --replay" >&2; exit 1; }
"${0:A:h}/tools/vrgpu" -- "$bin" --replay "$rep" --film "$tmp/below.mp4" | tee "$tmp/said"
below=(-i "$tmp/below.mp4") label=$(sed -n 's/^label: //p' "$tmp/said")
else
dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$rep/clip.mp4")

# The recorded frames over the clip, and a second before it to settle the temporal history and the streamed maps.
args=("${(@f)$(python3 -I - "$rep/state.json" "$dur" "$tmp" <<'EOF'
import json, sys
s = json.load(open(sys.argv[1])); dur = float(sys.argv[2]); tmp = sys.argv[3]
f = s['frames']; T = f[-1]['time']; ts = s.get('timeScale', 1)
sel = [x for x in f if x['time'] >= T - dur - 1.0]
clip = [x for x in sel if x['time'] >= T - dur]
with open(tmp + '/path.txt', 'w') as o:
    for x in sel:
        p = x['position']
        o.write('%.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %d\n' % (x['simTime'] / ts, p[0], p[2], p[1], x['yawDeg'], x['pitchDeg'], x['rollDeg'],
                                                                    x['exposure'], x['phase'], x['day']))
with open(tmp + '/concat.txt', 'w') as o:
    w = len(sel) - len(clip)
    for i, x in enumerate(clip):
        d = clip[i + 1]['time'] - x['time'] if i + 1 < len(clip) else 1 / 60
        # A still image's stream runs at 25 fps by default, which rounds 60 fps durations away: most frames vanished.
        o.write(f"file 'f_p{w + i:04d}.png'\noption framerate 1000\nduration {d:.6f}\n")
    o.write(f"file 'f_p{w + len(clip) - 1:04d}.png'\noption framerate 1000\n")
print(sel[0]['VR_CAM']); print(sel[0]['exposure']); print(sel[0]['simTime'] / ts); print(s['seed'])
print('%dx%d' % tuple(s['drawable'])); print('%dx%d' % (s['clip']['width'], s['clip']['height']))
print(s['renderScale']); print('--battery' if s['battery'] else ''); print('--nodither' if s.get('dither') is False else ''); print(ts)
EOF
)}")
cam=$args[1] exposure=$args[2] simTime=$args[3] seed=$args[4] size=$args[5] clipSize=$args[6] scale=$args[7] battery=$args[8] nodither=$args[9]
speed=$args[10]
# The report's replay commands carry --phase: the warm-up before the path then runs at the recorded hour too, so the wildlife in the
# air at the first frame is the recorded hour's.
pinned=(${=$(grep -o -m1 -E -- '--phase [-0-9.]+' "$rep/replay.txt" 2>/dev/null || true)})

VR_PATH=$tmp/path.txt VR_CAM=$cam VR_EXPOSURE=$exposure "${0:A:h}/tools/vrgpu" -- "$bin" --screenshot "$tmp/f.png" \
    --size $size --seed $seed --times $simTime --scale $scale --speed $speed $pinned ${battery:+$battery} ${nodither:+$nodither} > /dev/null
fi

# Labels, where Pillow is to hand (this ffmpeg has no drawtext).
labels=()
python3 -I - "$tmp" "$label" <<'EOF' 2>/dev/null && labels=(-i "$tmp/top.png" -i "$tmp/bot.png")
import sys
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.load_default(size=22)
for name, text in (('top', 'Bug report clip'), ('bot', sys.argv[2])):
    im = Image.new('RGBA', (int(f.getlength(text)) + 24, 40), (0, 0, 0, 150))
    ImageDraw.Draw(im).text((12, 7), text, font=f, fill=(255, 255, 255, 255))
    im.save(f'{sys.argv[1]}/{name}.png')
EOF
stack="[0:v]fps=60,setpts=PTS-STARTPTS[a0];[1:v]fps=60,setpts=PTS-STARTPTS,crop=$w:$h:0:0[b0]"
if (( $#labels )); then stack="$stack;[a0][2:v]overlay=12:12[a];[b0][3:v]overlay=12:12[b]"; else stack="$stack;[a0]null[a];[b0]null[b]"; fi
ffmpeg -loglevel error -y -i "$rep/clip.mp4" $below $labels \
    -filter_complex "$stack;[a][b]vstack=shortest=1,format=yuv420p" -c:v libx264 -crf 16 -preset slow -movflags +faststart "$tmp/film.mp4"
mv -f "$tmp/film.mp4" "$out"
trash "$tmp"
echo "$out"
