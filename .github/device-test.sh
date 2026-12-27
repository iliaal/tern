#!/usr/bin/env bash
# Drives the x86_64 test app on the running emulator against a Tern host on
# this machine whose shell starts "claude" through a script.
#
#   device-test.sh APK TERN OUT
set -uo pipefail
apk=$1 tern=$2 out=$3
pkg=so.stencil.tern.iliaaltest
work=$(mktemp -d)
mkdir -p "$out" "$work/bin" "$work/home" "$work/run"
chmod 700 "$work/run"

cat >"$work/bin/claude" <<'EOF'
#!/usr/bin/python3 -I
import json, os, select, signal, termios, time, tty
signal.signal(signal.SIGTTOU, signal.SIG_IGN)
old = termios.tcgetattr(0)
tty.setraw(0)
os.write(1, "\x1b]0;✳ Claude Code\x07\x1b]7501;state=done:app=claude\x07fake agent\r\n> ".encode())
def editor(own):
    termios.tcsetattr(0, termios.TCSADRAIN, old)
    pid = os.fork()
    if not pid:
        if own:
            os.setpgid(0, 0)
            os.tcsetpgrp(0, os.getpid())
        os.execvp("vi", ["vi", "@NOTE@"])
    os.waitpid(pid, 0)
    os.tcsetpgrp(0, os.getpgrp())
    tty.setraw(0)
    os.write(1, b"\r\n> ")
log = open("@TYPED@", "a", buffering=1)
working, box, tick = False, [], 0
def draw():
    # As an agent at work: rows change all the time, the input box is drawn again with them.
    cols, rows = os.get_terminal_size(0)
    out = "\x1b[?25l"
    for y in range(1, rows - 3):
        out += f"\x1b[{y};1H\x1b[2K" + ("*-+x"[(tick + y) % 4] + f" step {tick} of the work, line {y}")[:cols - 1]
    line = "".join(box)[-(cols - 4):]
    out += f"\x1b[{rows - 2};1H\x1b[2K> {line}\x1b[{rows - 1};1H\x1b[2K  work ctx:7%\x1b[{rows - 2};{len(line) + 3}H\x1b[?25h"
    os.write(1, out.encode())
while True:
    if working and not select.select([0], [], [], 0.04)[0]:
        tick += 1; draw(); continue
    b = os.read(0, 4096)
    if b == b"\x17":
        working = not working; box.clear()
        os.write(1, b"\x1b[?1049h" if working else b"\x1b[?1049l")
        continue
    if working:
        for c in b.decode("utf-8", "replace"):
            if c == "\x7f": box and box.pop()
            elif c in "\r\x03\x1b": box.clear()
            else: box.append(c)
    log.write(json.dumps([round(time.time(), 3), b.decode("utf-8", "replace")]) + "\n")
    if not b or b"\x04" in b:
        break
    if b in (b"\x07", b"\x05"):
        editor(b == b"\x07")
        continue
    if working:
        continue
    for c in b.decode("utf-8", "replace"):
        os.write(1, {"\r": b"\r\n> ", "\x7f": b"\b \b", "\x1b": b"^["}.get(c, c.encode()))
termios.tcsetattr(0, termios.TCSADRAIN, old)
EOF
cat >"$work/bin/agent" <<'EOF'
#!/bin/bash
sleep 1
exec @BIN@/claude --resume 1
EOF
sed -i "s#@TYPED@#$work/typed.jsonl#; s#@NOTE@#$work/note#; s#@BIN@#$work/bin#" "$work/bin/claude" "$work/bin/agent"
chmod +x "$work/bin/claude" "$work/bin/agent"
TYPED=$work/typed.jsonl
: >"$TYPED"

host() {
	env HOME="$work/home" PATH="$work/bin:$PATH" SHELL=/bin/bash XDG_RUNTIME_DIR="$work/run" \
		TERN_CONFIG_DIR="$work/home/tern" XDG_STATE_HOME="$work/home/state" \
		TERN_DAEMON_SOCKET="$work/run/d.sock" TERN_CRASH_REPORTS=0 "$tern" "$@"
}
mkdir -p "$work/home/tern"
echo '{"auto_update":false,"update_tools":false,"crash_reports":false}' >"$work/home/tern/settings.json"
touch "$work/keys"
chmod 600 "$work/keys"
host remote serve --user --relay none --no-stun --no-portmap --listen 0.0.0.0:8376 \
	--authorized-keys "$work/keys" >"$work/host.log" 2>&1 &
sleep 3
host daemon >"$work/daemon.log" 2>&1 &
sleep 4
host new session phone --cwd "$work/home" --json | tee "$out/new.json"
host ls --json >"$out/ls.json"
block=$(jq -r '.sessions[-1].tabs[0].blocks[0].id' "$out/ls.json")
echo "block $block"
types() { host send "$block" text "$1" && host send "$block" keys Enter; }

adb shell wm size 540x1200
adb shell wm density 210
adb shell settings put global hide_error_dialogs 1
adb shell settings put global window_animation_scale 0
adb install -r -t -g "$apk"
adb shell settings put secure show_ime_with_hard_keyboard 1
adb shell setprop debug.tern.args "'--control 7878'"
adb forward tcp:7878 tcp:7878
ctl() { HOME=$work/home timeout 90 "$tern" ctl --control 7878 "$*"; }
quiet() { ctl "$@" >"$work/last.txt" 2>&1 || echo "FAILED: $* : $(head -c 300 "$work/last.txt")"; }
# The input type the keyboard last started with (dumpsys lists the starts, oldest first).
current() { tr -d '\r' | awk '/StartInput #/ {n = 1} n && match($0, /inputType=0x[0-9a-f]+/) {last = substr($0, RSTART + 10, RLENGTH - 10); n = 0} END {print last}'; }
seen() {
	adb exec-out screencap -p >"$out/$1.png"
	adb shell dumpsys input_method >"$out/$1.ime.txt"
	cp "$out/$1.ime.txt" "$work/ime.txt"
	echo "$1: inputType=$(current <"$work/ime.txt") shown=$(grep -oE 'mInputShown=[a-z]+' "$work/ime.txt" | head -1) front=$(host process "$block" --json | jq -r .foreground.name)"
}

adb shell am start -W -n $pkg/so.stencil.platform.StencilActivity >/dev/null
for _ in $(seq 40); do ctl state >"$work/s.json" 2>/dev/null && grep -q viewport "$work/s.json" && break; sleep 5; done
quiet reduce-motion on
seen first
link=$(host remote pair | grep -m1 '^tern://pair?')
[[ -n $link ]] || { echo "no pairing link"; exit 1; }
# Nothing prints the link; the runner hides it all the same.
mask() {
	local v
	echo "::add-mask::$1"
	for v in $(grep -oE '=[^&]+' <<<"$1" | cut -c2-); do ((${#v} > 11)) && echo "::add-mask::$v"; done
	return 0
}
mask "$link"
echo "fields: $(grep -oE '[?&][a-z_]+=' <<<"$link" | tr -d '\n') addresses: $(grep -oE '=[0-9.]+%3A8376' <<<"$link" | wc -l)"
# The emulator reaches this machine as 10.0.2.2.
if grep -qE '=[0-9.]+%3A8376' <<<"$link"; then
	link=$(sed -E 's/=[0-9.]+%3A8376/=10.0.2.2%3A8376/' <<<"$link")
else
	link="$link&addr=10.0.2.2%3A8376"
fi
mask "$link"
adb shell am start -W -n $pkg/so.stencil.platform.StencilActivity -a android.intent.action.VIEW -d "'$link'" >/dev/null 2>&1
until_state() { # FILTER SECONDS
	local end=$((SECONDS + $2))
	while ((SECONDS < end)); do
		ctl state 2>/dev/null | jq -e "$1" >/dev/null 2>&1 && return 0
		sleep 3
	done
	echo "never: $1"
	return 1
}
for _ in $(seq 20); do ctl "click .tn-pp-pair" >/dev/null 2>&1 && echo "pair tapped" && break; sleep 3; done
until_state '[.hosts.hosts[]|select(.state=="Connected")]|length>1' 90
until_state '(.panes|length)>0' 60
watch_frames() { # NAME: what the screen shows while nobody types
	local n
	for n in 1 2 3 4 5 6; do
		adb exec-out screencap -p >"$out/$1-$n.png"
		ctl stats >"$out/$1-$n.stats.json" 2>&1
		echo "SCREEN $1-$n: $(stat -c %s "$out/$1-$n.png") bytes, $(date +%T)"
		sleep 4
	done
	adb shell dumpsys SurfaceFlinger --latency-clear >/dev/null 2>&1
	adb shell dumpsys SurfaceFlinger >"$out/$1.surfaces.txt" 2>&1
	adb shell dumpsys window windows | grep -E "Window #|mHasSurface|mDrawState|$pkg" >"$out/$1.windows.txt" 2>&1
}
watch_frames paired
seen paired
ctl state | jq -c '{focused, panes, sessions, hosts}' | sed -E 's/SHA256:[A-Za-z0-9+/]+/SHA256:…/g' >"$out/state-paired.json"
ctl a11y | sed -E 's/SHA256:[A-Za-z0-9+/]+/SHA256:…/g' >"$out/a11y-paired.txt"
types "$work/bin/agent"
sleep 10
adb shell input tap 270 400
sleep 3
watch_frames tapped
seen off-agent
ctl state | jq -c '{focused, panes, sessions, softkeys, focused_element}' >"$out/state-agent.json"
ctl a11y >"$out/a11y-agent.txt"

if [[ -n ${ON_BY_DEFAULT:-} ]]; then
	adb shell dumpsys input_method | current | grep -qx 0x28001 && echo "CASE fresh install, no setting touched: suggestions on" || echo "CASE fresh install: FAIL"
	quiet prefs keyboard
	sleep 6
	quiet prefs search autocorrect
	sleep 12
	adb exec-out screencap -p >"$out/setting.png"
	ctl "tree .pf-row" >"$out/tree-prefs.txt" 2>&1
	quiet prefs close
	sleep 6
	adb shell input tap 270 400
	sleep 10
else
# The switch, in the app's own settings.
quiet prefs keyboard
sleep 8
quiet prefs search autocorrect
sleep 25
seen setting-off
ctl a11y >"$out/a11y-prefs.txt"
ctl "tree .pf-row" >"$out/tree-prefs.txt" 2>&1
for s in "[role='switch'][aria-label*='autocorrect']" ".pf-row [role='switch']" ".pf-sw"; do
	if ctl "click $s" >"$work/last.txt" 2>&1; then echo "switched by $s"; break; else echo "no $s"; fi
done
sleep 15
seen setting-on
quiet prefs close
sleep 10
adb shell input tap 270 400
sleep 25
fi
seen on-agent
if [[ -x $4 ]]; then
	. "$4"
fi
host send "$block" keys Ctrl+d
sleep 15
seen on-shell
types "read -sp password: x"
sleep 15
seen on-password
host send "$block" keys Enter
types "vi CLAUDE.md"
sleep 15
seen on-vim
cp "$TYPED" "$out/typed.jsonl"
# A pairing link with Tern itself installed too: Android has to ask which app.
if [[ -f official/tern.apk && -z ${EDITOR_ONLY:-} ]]; then
	adb install -r official/tern.apk && adb shell am start -W -n so.stencil.tern/so.stencil.platform.StencilActivity >/dev/null
	sleep 8
	adb exec-out screencap -p >"$out/official.png"
	adb shell cmd package query-activities --brief -a android.intent.action.VIEW -d "'tern://pair?v=1&id=nope'"
	adb shell am start -a android.intent.action.VIEW -d "'tern://pair?v=1&id=nope'" >/dev/null
	sleep 4
	adb shell dumpsys activity activities | grep -m2 -E 'ResumedActivity'
	adb exec-out screencap -p >"$out/chooser.png"
	# The same from a link tapped in a terminal.
	adb shell input keyevent BACK
	adb shell am force-stop so.stencil.tern
	host send "$block" keys Escape
	host send "$block" text ":q!" && host send "$block" keys Enter
	sleep 2
	adb shell am start -W -n $pkg/so.stencil.platform.StencilActivity >/dev/null
	cat >"$work/bin/link" <<'EOF'
#!/bin/bash
clear
printf '\n  \e]8;;%s\e\\tern://TAP-HERE\e]8;;\e\\\n\nOpen it, then choose "Tern test".\n\n' 'tern://pair?v=1&id=nope'
EOF
	chmod +x "$work/bin/link"
	types "$work/bin/link"
	sleep 25
	adb exec-out screencap -p >"$out/link.png"
	adb shell input tap 150 176
	sleep 12
	adb exec-out screencap -p >"$out/link-tapped.png"
	ctl a11y | grep -oE '"name":"(Open|Copy link|Cancel)"' | sort | uniq -c
	ctl key Enter >/dev/null 2>&1
	sleep 12
	adb exec-out screencap -p >"$out/link-opened.png"
	adb shell dumpsys activity activities | grep -m1 -E 'ResumedActivity' | sed 's/^/link tapped:/'
fi
cp "$TYPED" "$out/typed.jsonl"
adb logcat -d -s tern AndroidRuntime DEBUG | grep -v 'tern://' | tail -200 >"$out/logcat.txt"
adb shell pidof $pkg
