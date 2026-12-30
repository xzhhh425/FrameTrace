#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
F="$PWD/.build/fixtures"
out=$(mktemp -d "$PWD/.build/cli-check.XXXXXX")
tool="$PWD/frametrace"
cd "$out"
check_exit() {
  local expected="$1" status=0
  shift
  "$tool" "$@" >stdout.txt 2>stderr.txt || status=$?
  if [ "$status" != "$expected" ]; then
    cat stderr.txt >&2
    echo "expected $expected, got $status for $*" >&2
    exit 1
  fi
}
check_exit 0 --help
grep -q -- '--fail-on-findings' stdout.txt
check_exit 1 --demo --out
test ! -s stdout.txt
check_exit 1 "$F/base.mp4" "$F/invalid.mp4"
test ! -s stdout.txt
check_exit 1 --demo --bad-flag
check_exit 2 --demo --fail-on-findings --json --out "带 空格的输出"
test ! -s stderr.txt
cmp stdout.txt <(cat "带 空格的输出/manifest.json"; printf '\n')
check_exit 1 --demo --no-images --out "带 空格的输出"
(cd "带 空格的输出" && shasum -a 256 -c SHA256SUMS)
check_exit 0 "$F/worker" --fail-on-findings --json
mv stdout.txt worker.json
check_exit 0 "$F/base.mp4" "$F/with-audio" --json --no-images --out cuts
for f in "$F"/with-audio/*.mp4; do
  ffmpeg -nostdin -v error -i "$f" -map 0:a:0 -c:a copy -f data -
done | shasum -a 256 > combined.txt
python3 - <<'PY'
import json
from pathlib import Path
x = json.loads(Path('worker.json').read_text())
assert len(x['B']['files']) == 5 and x['identicalPairs'] == 150
j = json.loads(Path('stdout.txt').read_text())
sha = Path('combined.txt').read_text().split()[0]
assert j['A']['audioPacketPayloadSha256'] == j['B']['audioPacketPayloadSha256'] == sha
assert j['A']['audioPacketCount'] == j['B']['audioPacketCount']
for p in Path('cuts').iterdir():
    assert '/Users/' not in p.read_text()
assert '/9j/4AAQ' not in Path('cuts/报告.html').read_text()
print('PASS  CLI status, stderr, JSON, refusal to overwrite, FFmpeg audio checksum, no private path')
PY
