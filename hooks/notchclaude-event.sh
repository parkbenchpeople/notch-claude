#!/bin/sh
# Notch Claude event hook: hands the event to the app as a JSON file in ~/.claude/claudebar/events.
# Used for errors, subagents, tasks and compaction. Prints nothing (UserPromptSubmit output would
# be added to the prompt) and always exits 0, so it can never block Claude.

base="$HOME/.claude/claudebar"
dir="$base/events"
mkdir -p "$dir" 2>/dev/null
input=$(cat)

sid=$(printf '%s' "$input" | plutil -extract session_id raw -o - - 2>/dev/null || true)
case "$sid" in *"Could not extract"*|"") sid=default ;; esac
sid=$(printf '%s' "$sid" | tr -cd 'A-Za-z0-9_-')
event=$(printf '%s' "$input" | plutil -extract hook_event_name raw -o - - 2>/dev/null || true)

# Remember which process is this Claude session, so the app can tell when it has closed
# (also when the terminal window is closed and Claude never says goodbye).
pids="$base/pids"
if [ "$event" = "SessionEnd" ]; then
  rm -f "$pids/$sid"
elif [ ! -f "$pids/$sid" ]; then
  p=$PPID; i=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ $i -lt 8 ]; do
    args=$(ps -o args= -p "$p" 2>/dev/null)
    case "$args" in
      *claudebar*|*notchclaude*) ;;                       # the shell running this hook
      *[Cc]laude*) mkdir -p "$pids"; echo "$p" > "$pids/$sid"; break ;;
    esac
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
    i=$((i + 1))
  done
fi

f="$dir/$(date +%s)-$$"
printf '%s' "$input" > "$f.tmp" && mv -f "$f.tmp" "$f.json"
exit 0
