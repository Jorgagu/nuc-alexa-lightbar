#!/usr/bin/env bash
# Map Claude Code state -> NUC light bar, coordinating across multiple sessions.
#
# Wire it into ~/.claude/settings.json (see README):
#   UserPromptSubmit -> working    Notification -> attention    Stop -> done
#
# Multiple concurrent Claude sessions share one light bar, so we reference-count:
# each session drops a marker file keyed by its session_id (from the hook JSON on
# stdin), and the bar shows the AGGREGATE state:
#   any session needs attention -> red
#   else any session working     -> rainbow
#   else                         -> off
# The bar only goes off when every session is idle.
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
STATE="${XDG_RUNTIME_DIR:-/tmp}/claude-lightbar"
mkdir -p "$STATE" 2>/dev/null || true

# session id from the hook payload on stdin (fallback: parent pid)
json="$(cat 2>/dev/null || true)"
sid="$(printf '%s' "$json" | sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
sid="${sid:-$PPID}"

# prune markers from crashed sessions (older than 2h)
find "$STATE" -maxdepth 1 -type f -mmin +120 -delete 2>/dev/null || true

case "${1:-}" in
  working)   rm -f "$STATE/$sid.attention"; : > "$STATE/$sid.working" ;;
  attention) : > "$STATE/$sid.attention" ;;
  done)      rm -f "$STATE/$sid.working" "$STATE/$sid.attention" ;;
  *) ;;
esac

if compgen -G "$STATE/*.attention" > /dev/null 2>&1; then
  eff=red
elif compgen -G "$STATE/*.working" > /dev/null 2>&1; then
  eff=rainbow
else
  eff=off
fi

# never block Claude: fire and forget, swallow errors
python3 "$DIR/lightbar.py" "$eff" >/dev/null 2>&1 &
exit 0
