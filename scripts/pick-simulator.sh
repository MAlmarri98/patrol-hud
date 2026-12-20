#!/bin/sh
# Prints an xcodebuild -destination string for the newest available iPhone simulator.
set -eu
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys,re
d=json.load(sys.stdin)["devices"]
best=None
for rt,devs in d.items():
    m=re.search(r"iOS-(\d+)-(\d+)",rt)
    if not m: continue
    v=(int(m[1]),int(m[2]))
    for x in devs:
        if "iPhone" in x["name"] and x.get("isAvailable",True):
            k=(v,"Pro" not in x["name"] and "Max" not in x["name"], x["name"])
            if best is None or k>best[0]: best=(k,x["udid"])
print(best[1] if best else "")
')
[ -n "$UDID" ] || { echo "no iPhone simulator found" >&2; exit 1; }
echo "platform=iOS Simulator,id=$UDID"
