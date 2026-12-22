#!/usr/bin/env bash
# Capture demo-mode screenshots on the same iPhone Duo simulator the test job used.
# Never fails the GitHub Actions job (always exits 0). The workflow also has
# continue-on-error. See docs/screenshots.md.
#
# 1. Outer / folded shots on the smaller display (compact chrome).
# 2. Unfold via the vendored `hinge` helper (private HID event Device Hub uses)
#    and capture the larger inner display at its real pixels.
# 3. Keep every genuine inner frame that is not a solid-black framebuffer.
#    Only the frames that are still black/empty fall back to
#    `-ForcedSizeClass regular` on the outer display, clearly labeled.
#    Do NOT use `simctl io screenConfig power` — it can crash SpringBoard and
#    does not change fold pose.
# 4. Embed a gzip+base64 of the PNGs in the job log (the artifacts API is 403
#    for this repo's GITHUB_TOKEN).
set +e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HINGE="${SCRIPT_DIR}/vendor/hinge/hinge"
CLASSIFY="${SCRIPT_DIR}/ci-screenshot-classify.py"
OUT="${RUNNER_TEMP:-/tmp}/screenshots"
mkdir -p "$OUT"
METHOD="$OUT/CAPTURE-METHOD.txt"
: > "$METHOD"

logm() { printf '%s\n' "$*" | tee -a "$METHOD"; }

run_to() {
  local secs="$1"; shift
  perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
}

classify() {
  python3 "$CLASSIFY" "$1" 2>/dev/null
}

# True if the PNG is a solid-black framebuffer (inner display while folded).
png_is_black() {
  local result
  result="$(classify "$1")"
  case "$result" in
    black\ *) return 0 ;;
    missing\ *) return 0 ;;
    *) return 1 ;;
  esac
}

# True if we should retry (black, empty status-bar-only, or missing).
png_needs_retry() {
  local result
  result="$(classify "$1")"
  echo "$result"
  case "$result" in
    ok\ *) return 1 ;;
    *) return 0 ;;
  esac
}

parse_displays() {
  python3 - "$1" << 'PY'
import re, sys
text = open(sys.argv[1], errors="replace").read()
found = []
for m in re.finditer(r"--display=(\d+)\s+\S+(?:\s+\(\S+\))?\s+(\d+)x(\d+)", text):
    i, w, h = int(m.group(1)), int(m.group(2)), int(m.group(3))
    found.append((w * h, i, w, h))
found = sorted(set(found))
if not found:
    sys.exit(0)
_, i, w, h = found[0]
print(f"OUTER_DISPLAY={i}")
print(f"OUTER_SIZE={w}x{h}")
_, i, w, h = found[-1]
print(f"INNER_DISPLAY={i}")
print(f"INNER_SIZE={w}x{h}")
PY
}

DESTINATION="${DESTINATION:-}"
DEST_KIND="${DEST_KIND:-}"
UDID="$(printf '%s' "$DESTINATION" | sed -n 's/.*id=\([^,]*\).*/\1/p')"
if [ -z "$UDID" ]; then
  echo "::warning::No simulator UDID in destination '$DESTINATION'; skipping screenshots"
  exit 0
fi
APP="$(find "${RUNNER_TEMP:-/tmp}/DerivedData/Build/Products" -maxdepth 3 -name AnyFinance.app -path '*iphonesimulator*' 2>/dev/null | head -n 1)"
if [ -z "$APP" ]; then
  echo "::warning::AnyFinance.app not found; skipping screenshots"
  exit 0
fi
echo "UDID=$UDID APP=$APP DEST_KIND=${DEST_KIND:-}"

{
  echo "Xcode: $(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
  echo "UDID=$UDID"
  echo "--- simctl subcommands mentioning fold/posture/hinge/display ---"
  xcrun simctl help 2>&1 | grep -i -E 'fold|posture|hinge|display|pose' || echo "(none)"
  echo "--- simctl io ---"
  xcrun simctl io --help 2>&1 | head -n 80
  echo "--- simctl ui ---"
  xcrun simctl ui --help 2>&1 | head -n 40
  echo "--- devices (Duo / this UDID) ---"
  xcrun simctl list devices | grep -i -E "$UDID|Duo" || true
  echo "--- devicectl displays ---"
  run_to 20 xcrun devicectl device info displays -d "$UDID" -q -j - || echo "(devicectl displays failed)"
} > "$OUT/simctl-fold-probe.txt" 2>&1

xcrun simctl boot "$UDID" 2>/dev/null
if xcrun simctl list devices | grep "$UDID" | grep -q "(Booted)"; then
  echo "already Booted"
else
  run_to 45 xcrun simctl bootstatus "$UDID" -b
  echo "bootstatus exit=$?"
fi
run_to 60 xcrun simctl install "$UDID" "$APP" || { echo "::warning::install failed ($?)"; exit 0; }
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100

{
  echo "--- simctl io enumerate ---"
  run_to 20 xcrun simctl io "$UDID" enumerate
  echo "--- display discovery ---"
  run_to 20 xcrun simctl io "$UDID" screenshot "$OUT/_discover.png"
} > "$OUT/display-discover.log" 2>&1
cat "$OUT/display-discover.log"
cat "$OUT/display-discover.log" >> "$OUT/simctl-fold-probe.txt"
rm -f "$OUT/_discover.png"

OUTER_DISPLAY=""
INNER_DISPLAY=""
OUTER_SIZE=""
INNER_SIZE=""
eval "$(parse_displays "$OUT/display-discover.log")"
echo "OUTER_DISPLAY=${OUTER_DISPLAY:-unset} (${OUTER_SIZE:-?}) INNER_DISPLAY=${INNER_DISPLAY:-unset} (${INNER_SIZE:-?})"
if [ -z "${OUTER_DISPLAY:-}" ]; then
  echo "::warning::Could not discover Duo display IDs; skipping screenshots"
  cat "$OUT/display-discover.log"
  exit 0
fi
if [ -z "${INNER_DISPLAY:-}" ]; then
  INNER_DISPLAY="$OUTER_DISPLAY"
fi

# Launch, wait, screenshot, retry if the frame is black or status-bar-only.
# Logs are always printed (do not return inside the redirected group).
shot() {
  local name="$1" size="$2" screen="$3" display="$4"
  local log="$OUT/${name}.log"
  local attempt wait_s result
  : > "$log"
  for attempt in 1 2 3 4; do
    {
      echo "=== $name size=$size screen=$screen display=$display attempt=$attempt ==="
      xcrun simctl terminate "$UDID" ai.anysoft.anyfinance >/dev/null 2>&1
      sleep 0.5
      if ! run_to 20 xcrun simctl launch "$UDID" ai.anysoft.anyfinance \
          -DemoMode -ForcedSizeClass "$size" -DemoScreen "$screen"
      then
        echo "launch failed"
      fi
      # First launch after install can take longer to first paint.
      if [ "$attempt" -eq 1 ]; then wait_s=5; else wait_s=$((2 + attempt)); fi
      echo "waiting ${wait_s}s for first paint"
      sleep "$wait_s"
      if run_to 25 xcrun simctl io "$UDID" screenshot --display="$display" --type=png "$OUT/$name.png" \
          && [ -s "$OUT/$name.png" ]; then
        echo "wrote $OUT/$name.png"
      elif run_to 25 xcrun simctl io "$UDID" screenshot --display="$display" "$OUT/$name.png" \
          && [ -s "$OUT/$name.png" ]; then
        echo "wrote $OUT/$name.png (no-type)"
      else
        echo "screenshot command failed"
        rm -f "$OUT/$name.png"
      fi
    } >>"$log" 2>&1
    result="$(classify "$OUT/$name.png")"
    echo "$result" >>"$log"
    echo "$name attempt $attempt: $result"
    case "$result" in
      ok\ *)
        cat "$log"
        echo "captured $name.png (--display=$display, $result)"
        return 0
        ;;
    esac
    echo "retrying $name ($result)"
  done
  cat "$log"
  echo "::warning::screenshot unusable for $name ($result)"
  return 1
}

# ---------- 1. Outer / folded (compact) ----------
logm "=== outer (folded, compact, display ${OUTER_DISPLAY}) ==="
shot outer-dashboard compact dashboard "$OUTER_DISPLAY"
shot outer-transactions compact transactions "$OUTER_DISPLAY"
shot outer-accounts compact accounts "$OUTER_DISPLAY"
shot settings-connect compact settings "$OUTER_DISPLAY"

# ---------- 2. Genuine inner-display capture via hinge ----------
UNFOLDED=0
logm "=== unfold attempt (vendored hinge v0.3.1, private HID event) ==="
# Do not call `simctl io screenConfig power` — it does not fold the device and
# has been observed to crash SpringBoard.
if [ -x "$HINGE" ]; then
  {
    echo "--- hinge version ---"
    "$HINGE" -v
    echo "--- hinge posture (before) ---"
    run_to 20 "$HINGE" -d "$UDID" -t 8 --json posture
    echo "--- hinge open (180) ---"
    run_to 25 "$HINGE" -d "$UDID" -t 8 open
    echo "open exit=$?"
    sleep 3
    echo "--- hinge orient portrait ---"
    run_to 20 "$HINGE" -d "$UDID" -t 8 orient portrait
    echo "orient exit=$?"
    sleep 2
    echo "--- hinge posture (after) ---"
    run_to 20 "$HINGE" -d "$UDID" -t 8 --json posture
  } > "$OUT/hinge.log" 2>&1
  cat "$OUT/hinge.log"
  cat "$OUT/hinge.log" >> "$OUT/simctl-fold-probe.txt"

  if python3 - "$OUT/hinge.log" << 'PY'
import json, sys
text = open(sys.argv[1], errors="replace").read()
objs, buf, depth = [], "", 0
for ch in text:
    if ch == "{":
        buf = "{" if depth == 0 else buf + ch
        depth += 1
    elif ch == "}":
        buf += ch
        depth -= 1
        if depth == 0 and buf:
            objs.append(buf)
            buf = ""
    elif depth:
        buf += ch
after = None
for raw in reversed(objs):
    try:
        after = json.loads(raw)
    except json.JSONDecodeError:
        continue
    if "angle" in after or "activeDisplay" in after or "displays" in after:
        break
    after = None
print("parsed-posture", after)
if not after:
    sys.exit(1)
angle = after.get("angle")
try:
    if angle is not None and float(angle) >= 160:
        sys.exit(0)
except (TypeError, ValueError):
    pass
active = (after.get("activeDisplay") or "").lower()
if "lcd-1" in active or "primary-1" in active or "inner" in active:
    sys.exit(0)
for d in after.get("displays") or []:
    if not d.get("active"):
        continue
    size = d.get("size") or [0, 0]
    try:
        a, b = int(size[0]), int(size[1])
    except (TypeError, ValueError, IndexError):
        continue
    if max(a, b) >= 2000:
        sys.exit(0)
sys.exit(1)
PY
  then
    UNFOLDED=1
    logm "hinge reports the device is unfolded (see hinge.log)."
  else
    logm "hinge did not confirm an unfolded inner display (see hinge.log)."
  fi
else
  logm "hinge binary is missing at $HINGE"
fi

# Per-file source is written to $OUT/$name.source
# (genuine-inner-display | fallback-forced-regular-on-outer | failed).
# Sidecar files, not associative arrays: /bin/bash on the runner is 3.2.
INNER_NAMES="inner-dashboard inner-transactions-list inner-transaction-detail inner-accounts-net-worth"
INNER_SCREENS="dashboard transactions transaction-detail accounts-net-worth"
set_source() { printf '%s
' "$2" > "$OUT/$1.source"; }
get_source() { cat "$OUT/$1.source" 2>/dev/null; }

fallback_needed=""
if [ "$UNFOLDED" -eq 1 ]; then
  logm "=== genuine inner shots (display ${INNER_DISPLAY}, ForcedSizeClass regular) ==="
  i=0
  for name in $INNER_NAMES; do
    i=$((i + 1))
    screen=$(echo "$INNER_SCREENS" | awk -v n="$i" '{print $n}')
    shot "$name" regular "$screen" "$INNER_DISPLAY"
    result="$(classify "$OUT/$name.png")"
    echo "genuine $name: $result"
    case "$result" in
      ok\ *)
        set_source "$name" "genuine-inner-display"
        # Keep a copy so a later fallback cannot overwrite a good genuine frame.
        cp -f "$OUT/$name.png" "$OUT/${name}.genuine.png"
        logm "$name: GENUINE inner display ($result)"
        ;;
      *)
        logm "$name: genuine capture unusable ($result); will fall back"
        fallback_needed="$fallback_needed $name"
        rm -f "$OUT/$name.png"
        ;;
    esac
  done
else
  fallback_needed=" $INNER_NAMES"
fi

# ---------- 3. Fallback only for frames we do not already have ----------
if [ -n "${fallback_needed// }" ]; then
  logm "=== fallback: ForcedSizeClass regular on outer display ${OUTER_DISPLAY} ==="
  if [ "$UNFOLDED" -eq 1 ] && [ -x "$HINGE" ]; then
    {
      echo "--- hinge close ---"
      run_to 25 "$HINGE" -d "$UDID" -t 8 close
      echo "close exit=$?"
      sleep 3
      echo "--- hinge posture (after close) ---"
      run_to 20 "$HINGE" -d "$UDID" -t 8 --json posture
    } >> "$OUT/hinge.log" 2>&1
    tail -n 50 "$OUT/hinge.log"
  fi
  i=0
  for name in $INNER_NAMES; do
    i=$((i + 1))
    screen=$(echo "$INNER_SCREENS" | awk -v n="$i" '{print $n}')
    case " $fallback_needed " in
      *" $name "*) ;;
      *) continue ;;
    esac
    shot "$name" regular "$screen" "$OUTER_DISPLAY"
    result="$(classify "$OUT/$name.png")"
    echo "fallback $name: $result"
    case "$result" in
      ok\ *)
        set_source "$name" "fallback-forced-regular-on-outer"
        logm "$name: FALLBACK regular-width on outer display ($result). Layout preview only — not the physical inner panel, crease, or inner system bars."
        ;;
      *)
        set_source "$name" "failed"
        logm "$name: FAILED ($result)"
        ;;
    esac
  done
fi

# If the first outer/settings shots were empty (app had not painted yet), retry now
# that the simulator has already launched the app successfully.
for name_screen in "outer-dashboard dashboard" "outer-transactions transactions" "outer-accounts accounts" "settings-connect settings"; do
  name="${name_screen%% *}"
  screen="${name_screen#* }"
  result="$(classify "$OUT/$name.png")"
  case "$result" in
    ok\ *) logm "$name: compact outer ($result)" ;;
    *)
      logm "$name: first compact capture was $result; retrying"
      shot "$name" compact "$screen" "$OUTER_DISPLAY"
      result="$(classify "$OUT/$name.png")"
      logm "$name: compact outer retry ($result)"
      ;;
  esac
done

# Restore any genuine copies that a retry should not have touched (they weren't).
for name in $INNER_NAMES; do
  if [ -s "$OUT/${name}.genuine.png" ] && [ "$(get_source "$name")" = "genuine-inner-display" ]; then
    cp -f "$OUT/${name}.genuine.png" "$OUT/$name.png"
  fi
done

xcrun simctl terminate "$UDID" ai.anysoft.anyfinance >/dev/null 2>&1
xcrun simctl status_bar "$UDID" clear >/dev/null 2>&1

echo "=== CAPTURE-METHOD ==="
cat "$METHOD"
echo "=== artifact listing ==="
ls -la "$OUT"
echo "PNG count: $(ls -1 "$OUT"/*.png 2>/dev/null | wc -l)"

if ls "$OUT"/*.png >/dev/null 2>&1; then
  ( cd "$OUT" && tar -czf screenshots-pngs.tgz -- *.png CAPTURE-METHOD.txt )
  echo "-----BEGIN SCREENSHOTS TAR.GZ-----"
  base64 < "$OUT/screenshots-pngs.tgz"
  echo "-----END SCREENSHOTS TAR.GZ-----"
  echo "tarball $(wc -c < "$OUT/screenshots-pngs.tgz") bytes"
else
  echo "::warning::No PNG screenshots were captured."
fi
exit 0
