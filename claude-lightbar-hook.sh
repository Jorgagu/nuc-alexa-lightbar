#!/usr/bin/env bash
# Map Claude Code state -> NUC light bar, coordinating across multiple sessions.
#
# Wire it into ~/.claude/settings.json (see README):
#   UserPromptSubmit -> working   Notification -> attention   Stop -> done
#   PostToolUse      -> check      (flashes a warning only on a tool error)
#
# Concurrent Claude sessions share one bar, so we reference-count: each session
# drops a marker keyed by its session_id (from the hook JSON on stdin), and the
# bar shows the aggregate state:
#   any session attention -> red ; else any working -> rainbow ; else -> IDLE.
# Momentary cues on top of that: an aurora flash when the last session finishes
# (turn done), and a warning blink when a tool errors.
set -u

# Effect shown when no session is active (idle / resting state). "bluegreen" is
# the Alexa idle look; set to "off" if you want the bar dark at rest.
IDLE="bluegreen"

DIR="$(cd "$(dirname "$0")" && pwd)"
# Shared, fixed path so the user hooks AND the root boot/resume service agree on
# state (XDG_RUNTIME_DIR is per-user and invisible to a root service).
STATE="/tmp/claude-lightbar"
mkdir -p "$STATE" 2>/dev/null || true
chmod 0777 "$STATE" 2>/dev/null || true

json="$(cat 2>/dev/null || true)"
sid="$(printf '%s' "$json" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
sid="${sid:-$PPID}"

find "$STATE" -maxdepth 1 -type f -mmin +120 -delete 2>/dev/null || true

action="${1:-}"

# PostToolUse: only react to a real tool error; otherwise just keep the working
# marker (no light write, avoids churn on every tool call).
if [ "$action" = check ]; then
  case "$json" in
    *'"is_error":true'*|*'"is_error": true'*) action=error ;;
    *) rm -f "$STATE/$sid.attention"; : > "$STATE/$sid.working"; exit 0 ;;
  esac
fi

case "$action" in
  working)   rm -f "$STATE/$sid.attention"; : > "$STATE/$sid.working" ;;
  attention) : > "$STATE/$sid.attention" ;;
  done)      rm -f "$STATE/$sid.working" "$STATE/$sid.attention" ;;
  error)     : ;;   # momentary; leaves markers as-is
  *) ;;
esac

if compgen -G "$STATE/*.attention" > /dev/null 2>&1; then eff=red
elif compgen -G "$STATE/*.working" > /dev/null 2>&1; then eff=rainbow
else eff="$IDLE"; fi

apply() { python3 "$DIR/lightbar.py" "$1" >/dev/null 2>&1; }

if [ "$action" = error ]; then
  ( apply warning; sleep 2; apply "$eff" ) &          # blink, then back to state
elif [ "$action" = "done" ] && [ "$eff" = "$IDLE" ]; then
  ( apply aurora; sleep 1; apply "$IDLE" ) &          # finished cue, then idle
else
  apply "$eff" &
fi
exit 0
