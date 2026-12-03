#!/bin/sh
# Builds Notch Claude, installs the Claude Code hooks, and (optionally) starts it at login.
#   ./install.sh            build + hooks + launch
#   ./install.sh --login    also start Notch Claude automatically when you log in
#   ./install.sh --uninstall
#
# The hooks are the same ones Touchbar Claude uses (~/.claude/claudebar), so both apps can run side by side.
set -e
cd "$(dirname "$0")"
HOOK_DIR="$HOME/.claude/claudebar"
SETTINGS="$HOME/.claude/settings.json"
AGENT="$HOME/Library/LaunchAgents/com.parkbenchpeople.notchclaude.plist"
APP="build/Notch Claude.app"

if [ "$1" = "--uninstall" ]; then
  launchctl unload "$AGENT" 2>/dev/null || true
  rm -f "$AGENT"; pkill -x NotchClaude || true
  if pgrep -x TouchbarClaude >/dev/null 2>&1; then
    echo "Touchbar Claude is still running, so the Claude Code hooks stay in place."
  elif [ -f "$SETTINGS" ]; then
    python3 - "$SETTINGS" <<'PY'
import json, sys
p = sys.argv[1]
s = json.load(open(p))
hooks = s.get("hooks", {})
for ev in list(hooks):
    hooks[ev] = [g for g in hooks[ev] if not any(k in h.get("command", "") for h in g.get("hooks", []) for k in ("claudebar-hook", "notchclaude-"))]
    if not hooks[ev]: del hooks[ev]
if not hooks: s.pop("hooks", None)
if "claudebar" in s.get("statusLine", {}).get("command", ""): s.pop("statusLine")
json.dump(s, open(p, "w"), indent=2)
PY
    rm -rf "$HOOK_DIR"
  else
    rm -f "$HOOK_DIR"/notchclaude-*.sh
    rm -rf "$HOOK_DIR/events" "$HOOK_DIR/permissions" "$HOOK_DIR/pids" "$HOOK_DIR/notch"
  fi
  echo "Notch Claude removed."
  exit 0
fi

sh ./build.sh
mkdir -p "$HOOK_DIR"
cp hooks/claudebar-hook.sh "$HOOK_DIR/claudebar-hook.sh"
chmod +x "$HOOK_DIR/claudebar-hook.sh"
cp hooks/claudebar-statusline.sh "$HOOK_DIR/claudebar-statusline.sh"
chmod +x "$HOOK_DIR/claudebar-statusline.sh"
cp hooks/notchclaude-event.sh "$HOOK_DIR/notchclaude-event.sh"
chmod +x "$HOOK_DIR/notchclaude-event.sh"
cp hooks/notchclaude-permission.sh "$HOOK_DIR/notchclaude-permission.sh"
chmod +x "$HOOK_DIR/notchclaude-permission.sh"

mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] && cp "$SETTINGS" "$SETTINGS.notchclaude-backup"
python3 - "$SETTINGS" <<'PY'
import json, os, sys
p = sys.argv[1]
s = json.load(open(p)) if os.path.exists(p) else {}
mood = lambda st: '"$HOME/.claude/claudebar/claudebar-hook.sh" ' + st
event = '"$HOME/.claude/claudebar/notchclaude-event.sh"'
permission = '"$HOME/.claude/claudebar/notchclaude-permission.sh"'
# (event, matcher, command, timeout in seconds)
wanted = [
    # What the mascot is doing (the Touchbar Claude hooks)
    ("SessionStart", None, mood("idle"), 5),
    ("UserPromptSubmit", None, mood("working"), 5),
    ("PreToolUse", "*", mood("working"), 5),
    ("PostToolUse", "*", mood("working"), 5),
    ("Notification", "permission_prompt", mood("waiting"), 5),
    ("Notification", "elicitation_dialog", mood("waiting"), 5),
    ("Notification", "agent_needs_input", mood("waiting"), 5),
    ("Stop", None, mood("done"), 5),
    ("SessionEnd", None, mood("end"), 5),
    # Notch Claude extras: errors, helpers, tasks, compaction, and noticing when Claude closes
    ("SessionStart", None, event, 5),
    ("UserPromptSubmit", None, event, 5),
    ("Stop", None, event, 5),
    ("StopFailure", None, event, 5),
    ("PostToolUseFailure", None, event, 5),
    ("PreToolUse", "TodoWrite|mcp__ccd_turn__update_plan", event, 5),   # to-do lists and the Claude app's plan, for "3/7"
    ("SubagentStart", None, event, 5),
    ("SubagentStop", None, event, 5),
    ("TaskCreated", None, event, 5),
    ("TaskCompleted", None, event, 5),
    ("PreCompact", None, event, 5),
    ("PostCompact", None, event, 5),
    ("SessionEnd", None, event, 5),
    # Allow / Deny in the notch (waits at most what you set in Settings, 5 minutes tops)
    ("PermissionRequest", "*", permission, 300),
]
ours = ("claudebar-hook", "notchclaude-")
hooks = s.setdefault("hooks", {})
for ev in {w[0] for w in wanted}:
    hooks[ev] = [g for g in hooks.get(ev, []) if not any(k in h.get("command", "") for h in g.get("hooks", []) for k in ours)]
for ev, matcher, command, timeout in wanted:
    g = {"hooks": [{"type": "command", "command": command, "timeout": timeout}]}
    if matcher: g = {"matcher": matcher, **g}
    hooks[ev].append(g)
# Status line: only claim it if you don't already have one (it prints nothing).
if "statusLine" not in s:
    s["statusLine"] = {"type": "command", "command": '"$HOME/.claude/claudebar/claudebar-statusline.sh"'}
elif "claudebar" not in s["statusLine"].get("command", ""):
    print("You already have a statusLine, so plan usage % won't be shown in the notch.")
json.dump(s, open(p, "w"), indent=2)
print("Hooks installed in", p)
PY

if [ "$1" = "--login" ]; then
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.parkbenchpeople.notchclaude</string>
  <key>ProgramArguments</key><array><string>$(pwd)/$APP/Contents/MacOS/NotchClaude</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
PLIST
  launchctl unload "$AGENT" 2>/dev/null || true
  launchctl load "$AGENT"
  echo "Notch Claude will start at login."
fi

pkill -x NotchClaude 2>/dev/null || true
sleep 0.5
open "$APP"
echo "Notch Claude is running. Look at your notch."
