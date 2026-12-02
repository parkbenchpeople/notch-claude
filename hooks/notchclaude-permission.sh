#!/bin/sh
# Notch Claude permission hook: shows Claude's permission question in the notch with Allow / Deny.
#
# It only waits when the app is running with "Allow and Deny in the notch" turned on, and only
# for a limited time (60 s by default). Without an answer it prints nothing and steps aside,
# so Claude asks in the terminal as usual. "Answer in Terminal" in the notch does that at once.

base="$HOME/.claude/claudebar"
input=$(cat)

# The session is waiting for you (the mascot shrugs), whatever happens next.
printf '%s' "$input" | "$base/claudebar-hook.sh" waiting >/dev/null 2>&1

# Is the app there to ask? It touches this file every 2 s while the feature is on.
hb="$base/notch/heartbeat"
[ -f "$hb" ] || exit 0
now=$(date +%s)
seen=$(stat -f %m "$hb" 2>/dev/null || echo 0)
[ $((now - seen)) -le 6 ] || exit 0

wait=$(cat "$base/notch/permission-wait" 2>/dev/null | tr -cd '0-9')
[ -n "$wait" ] || wait=60
[ "$wait" -gt 290 ] && wait=290

dir="$base/permissions"
mkdir -p "$dir" 2>/dev/null
req="$dir/$now-$$"          # the app reads our pid from the name to know we're still waiting
printf '%s' "$input" > "$req.tmp" && mv -f "$req.tmp" "$req.json"

i=0
while [ $i -lt $((wait * 4)) ]; do
  if [ -f "$req.answer" ]; then
    answer=$(cat "$req.answer")
    rm -f "$req.json" "$req.answer"
    case "$answer" in
      allow)
        printf '%s' "$input" | "$base/claudebar-hook.sh" working >/dev/null 2>&1
        printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
        ;;
      deny)
        printf '%s' "$input" | "$base/claudebar-hook.sh" working >/dev/null 2>&1
        printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user denied this from Notch Claude."}}}'
        ;;
    esac
    exit 0   # anything else ("terminal"): no decision, Claude asks as usual
  fi
  sleep 0.25
  i=$((i + 1))
done

rm -f "$req.json"
exit 0
