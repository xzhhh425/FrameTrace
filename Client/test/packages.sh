#!/bin/bash
# Verify the actual distribution archives without executing an installer.
set -euo pipefail
cd "$(dirname "$0")/../.."
version=$(node -p "require('./Client/package.json').version")
targets=("$@")
if [ "${#targets[@]}" -eq 0 ]; then targets=(linux-arm64 linux-x64 win32-arm64 win32-x64); fi
for target in "${targets[@]}"; do
  case "$target" in
    linux-arm64|linux-x64) file="FrameTrace-$version-Linux-${target#*-}.deb" ;;
    win32-arm64|win32-x64) file="FrameTrace-$version-Windows-${target#*-}.exe" ;;
    *) echo "Unknown target $target" >&2; exit 1 ;;
  esac
  test -s "dist/packages/$file"
  docker run --rm --network none \
    -v "$PWD/dist/packages/$file:/package:ro" -v "$PWD/dist/web:/web:ro" \
    -v "$PWD/Client/desktop/main.cjs:/expected.cjs:ro" \
    "${FRAMETRACE_TOOLKIT:-frametrace-local-toolkit:1}" sh -ec '
    target=$1
    case "$target" in
      linux-*)
        arch=$(dpkg-deb --field /package Architecture)
        case "$target" in
          linux-arm64) test "$arch" = arm64 ;;
          linux-x64) test "$arch" = amd64 ;;
        esac
        dpkg-deb -x /package /tmp/pkg
        desktop-file-validate /tmp/pkg/usr/share/applications/frametrace.desktop
        cd /tmp/pkg/opt/frametrace
        test -x frametrace
        test "$(stat -c "%u:%g:%a" chrome-sandbox)" = "0:0:4755"
        binary=frametrace ;;
      win32-*)
        7z x -tNsis -y /package -o/tmp/pkg >/tmp/installer.log
        grep -q "Everything is Ok" /tmp/installer.log
        cd /tmp/pkg
        binary=FrameTrace.exe ;;
    esac
    file "$binary"
    case "$target" in
      *-arm64) file "$binary" | grep -Eiq "aarch64|arm64" ;;
      *-x64) file "$binary" | grep -iq "x86-64" ;;
    esac
    for f in /web/*; do cmp "$f" "resources/app/ui/${f##*/}"; done
    cmp /expected.cjs resources/app/main.cjs
    test -f LICENSE
    test -f LICENSES.chromium.html
    test ! -e resources/default_app.asar
    echo "PASS $target"
    ' sh "$target"
done
