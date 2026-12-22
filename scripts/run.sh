#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; OUT="$ROOT/out"; APP="$ROOT/ColorPanelProbe.app"; EXE="$APP/Contents/MacOS/ColorPanelProbe"
mkdir -p "$OUT" "$APP/Contents/MacOS"; cp Info.plist "$APP/Contents/Info.plist"
{ sw_vers; uname -a; xcodebuild -version; } > "$OUT/env.txt" 2>&1
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos27.0 main.swift -o "$EXE" > "$OUT/build.log" 2>&1 || { cat "$OUT/build.log"; exit 1; }
python3 scripts/grant-screen-capture.py com.throwtop.color-panel-probe "$EXE" > "$OUT/grant.txt" 2>&1 || true
AP="$HOME/Library/Group Containers/group.apple.replayd/ScreenCaptureApprovals.plist"; mkdir -p "$(dirname "$AP")"
for r in "/opt/hca/hosted-compute-agent" com.throwtop.color-panel-probe "$EXE"; do defaults write "$AP" "$r" -date "3024-01-01 00:00:00 +0000"; done
for scale in 1 2; do for ap in light dark; do
  defaults delete com.throwtop.color-panel-probe >/dev/null 2>&1
  perl -e 'alarm shift; exec @ARGV' 75 /usr/bin/open -W -n "$APP" --args "$OUT" $ap $scale || echo "FAILED $ap $scale" | tee -a "$OUT/run.log"
done; done
ls -R "$OUT" | head -150; cat "$OUT"/log-*.txt | head -120
