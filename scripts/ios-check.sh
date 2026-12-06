#!/bin/zsh
# Runs on GitHub, never on John's Mac: the iPhone app's self-test in the simulator (pretend WhatsApp page only),
# then a light and dark picture of each screen. Usage: ios-check.sh <built .app> <picture folder>
set -u
APP="$1"; OUT="$2"; mkdir -p "$OUT"
[ -d "$APP" ] || { echo "no .app found"; exit 1; }
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[x for k,v in d.items() if "iOS" in k for x in v if "iPhone" in x["name"]]
pick=[x for x in c if "Pro" in x["name"] and "Max" not in x["name"]] or c
print(pick[-1]["udid"])')
[ -n "$UDID" ] || { echo "no iPhone simulator on this runner"; exit 1; }
echo "simulator $UDID"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"
BID=com.johnhesch.chatshelf.ios
rc=0
echo "== self-test =="
perl -e 'alarm 300; exec @ARGV' xcrun simctl launch --console --terminate-running-process "$UDID" $BID --selftest > "$OUT/selftest.txt" 2>&1 || true
grep SELFTEST "$OUT/selftest.txt" || tail -40 "$OUT/selftest.txt"
grep -q "SELFTEST DONE: 0 failed" "$OUT/selftest.txt" || rc=1
for mode in light dark; do
  xcrun simctl ui "$UDID" appearance $mode
  for s in main chat add signin settings hidden empty; do
    xcrun simctl terminate "$UDID" $BID >/dev/null 2>&1 || true
    xcrun simctl launch "$UDID" $BID --shots $s >/dev/null || rc=1
    sleep 8
    xcrun simctl io "$UDID" screenshot "$OUT/$s-$mode.png" >/dev/null 2>&1 || rc=1
  done
done
xcrun simctl terminate "$UDID" $BID >/dev/null 2>&1 || true
xcrun simctl shutdown "$UDID" || true
ls -la "$OUT"
exit $rc
