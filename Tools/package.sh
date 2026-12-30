#!/bin/bash
# Assemble a local distribution and test the unzipped application and CLI.
set -euo pipefail
cd "$(dirname "$0")/.."
archive="${1:-FrameTrace-1.1.0-macOS-universal.zip}"
if [[ -e "$archive" || -L "$archive" ]]; then
  echo "目标已存在，请换一个新的压缩包文件名。" >&2
  exit 1
fi
app="dist/帧探.app"
codesign --verify --strict --deep "$app"
for cpu in arm64 x86_64; do
  lipo -verify_arch "$cpu" "$app/Contents/MacOS/FrameTrace"
done
tmp=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
root="$tmp/帧探"
mkdir -p "$root/Docs"
ditto "$app" "$root/帧探.app"
cp frametrace README.md "$root/"
cp Docs/*.{md,png} "$root/Docs/"
"$root/frametrace" --demo --json --out "$root/示例报告" > "$tmp/original.json"
python3 - "$root" <<'PY'
import sys, zipfile
from pathlib import Path
root = Path(sys.argv[1])
# Write the ZIP UTF-8 filename flag explicitly through zipfile. Some macOS
# archivers store UTF-8 bytes without marking the encoding for other readers.
with zipfile.ZipFile(root.parent/'release.zip', 'x', zipfile.ZIP_DEFLATED) as z:
    for path in sorted(root.rglob('*')):
        if path.name != '.DS_Store':
            z.write(path, path.relative_to(root.parent))
PY
ditto -x -k "$tmp/release.zip" "$tmp/check"
unpacked="$tmp/check/帧探"
codesign --verify --deep --strict "$unpacked/帧探.app"
diff -qr "$root" "$unpacked"
(cd "$unpacked/示例报告" && shasum -a 256 -c SHA256SUMS)
(cd "$unpacked" && ./frametrace --demo --json > "$tmp/unpacked.json")
python3 - "$tmp" <<'PY'
import json, sys, zipfile
from pathlib import Path
folder = Path(sys.argv[1])
a, b = [json.loads((folder / (name+'.json')).read_text()) for name in ('original','unpacked')]
for report in (a,b):
    assert report['example'] and report['decodedPairs']==288
    assert [f['kind'] for f in report['findings']]==['offset','freeze','audio']
    assert report['findings'][0]['offsetFrames']==6
    del report['created']
assert a == b
with zipfile.ZipFile(folder/'release.zip') as z:
    assert z.testzip() is None
    assert '帧探/帧探.app/Contents/MacOS/FrameTrace' in z.namelist()
    assert '帧探/示例报告/报告.html' in z.namelist()
    assert all(item.flag_bits & 0x800 for item in z.infolist())
    assert not any('.build/' in s or '.DS_Store' in s or '__MACOSX/' in s for s in z.namelist())
    assert sum(s.endswith('.mp4') for s in z.namelist()) == 2
print("PASS  extracted code signature, files, CLI, demo and offline checksums")
PY
mv -n "$tmp/release.zip" "$archive"
test ! -e "$tmp/release.zip"
shasum -a 256 "$archive"
