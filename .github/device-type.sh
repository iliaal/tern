# Sourced by device-test.sh with the agent in front and the switch on: taps
# Gboard's own keys and logs what the program read for each case.
EDITOR_ONLY=${EDITOR_ONLY:-}
. .github/device-keys.sh
keys() {
	local i cmd=''
	for ((i = 0; i < ${#1}; i++)); do cmd+="input tap $(at "${1:i:1}"); "; done
	adb shell "$cmd"
}
glide() { # letters
	local i cmd='' x0 y0 x1 y1 k
	read -r x0 y0 < <(at "${1:0:1}")
	cmd="input motionevent DOWN $x0 $y0; "
	for ((i = 1; i < ${#1}; i++)); do
		read -r x1 y1 < <(at "${1:i:1}")
		for k in 1 2 3; do cmd+="input motionevent MOVE $((x0 + (x1 - x0) * k / 3)) $((y0 + (y1 - y0) * k / 3)); "; done
		x0=$x1 y0=$y1
	done
	adb shell "$cmd input motionevent UP $x0 $y0"
}
row() { adb shell input tap "$1" $ROWY; }
case_is() { echo "{\"case\": \"$1\"}" >>"$TYPED"; }
report() {
	python3 -I - "$TYPED" <<'EOF'
import json, sys
case, reads, want = None, [], None
def show():
    if case is None: return
    sent = "".join(reads); text = []
    for c in sent:
        if c == "\x7f":
            if text: text.pop()
            else: text.append("<backspace past start>")
        else: text.append(c)
    plain = "".join(text)
    if want:
        got, typed, meant = plain.lower().split(), want[0].split(), want[1].split()
        odd = [g for g, t, m in zip(got, typed, meant) if g not in (t, m)]
        whole = len(got) == len(typed)
        print(f"CASE {case}: {'ok' if whole and not odd else 'LOOK'}: {sum(g == m for g, m in zip(got, meant))} of {len(meant)} words as meant, odd {odd}, words {len(got)} of {len(typed)}")
    print(f"CASE {case}: reads={len(reads)} sent={sent!r} text={''.join(text)!r}")
for line in open(sys.argv[1]):
    v = json.loads(line)
    if isinstance(v, dict):
        show(); case, reads = v["case"], []; want = (v["typed"], v["meant"]) if "typed" in v else None
    else: reads.append(v[1])
show()
EOF
}
fresh() { row 151; sleep 2; adb shell input tap $(at c); sleep 3; }

typing() {
case_is "ctrl, then c"; fresh
case_is "a typo and a space"; keys "hello wprld "; sleep 5
adb exec-out screencap -p >"$out/typo.png"
case_is "after it: Enter"; keys "~"; sleep 4
case_is "a sentence without pauses"; keys "this is a longer sentence that i type without any pause at all "; sleep 6
case_is "after it: Enter"; keys "~"; sleep 4
case_is "a word, then Esc in the key row"; keys "the"; sleep 2
adb exec-out screencap -p >"$out/composing.png"; row 32; sleep 5
case_is "a word, then left in the key row"; keys "word"; row 269; sleep 5
case_is "after left, two letters and a space"; keys "ok "; sleep 5
case_is "a word, then the keyboard's Enter"; keys "send~"; sleep 5
case_is "a word, ctrl in the key row, c"; keys "stop"; fresh
case_is "glide typing hello, world"; glide hello; sleep 3; glide world; sleep 4
adb exec-out screencap -p >"$out/glide.png"
case_is "after it: Enter"; keys "~"; sleep 4
case_is "a word and a space, then another suggestion"; keys "good "; sleep 4
adb shell uiautomator dump --windows /sdcard/w.xml >/dev/null; adb shell cat /sdcard/w.xml | grep -oE 'content-desc="[^"]+"[^>]*bounds="\[[0-9]+,764\]\[[0-9]+,822\]"' | sed -E 's/content-desc="([^"]*)".*bounds="(.*)"/strip \1 \2/'
keys "mornint"; sleep 4
adb exec-out screencap -p >"$out/strip.png"
adb shell input tap 268 793; sleep 5
adb exec-out screencap -p >"$out/strip-picked.png"
case_is "after it: Enter"; keys "~"; sleep 4
case_is "swipe on the space bar, two letters"; keys "one two "; sleep 2; adb shell input swipe 296 1098 230 1098 700; sleep 3; keys "ab"; sleep 3
case_is "after it: Enter"; keys "~"; sleep 4
case_is "after a fresh start: the keyboard's Delete"; row 32; sleep 3; adb shell input tap 496 1025; sleep 3
for n in 1 2 3 4 5 6 7 8 9 10; do
	keys "~"; sleep 2; fresh
	case_is "fresh first word $n"; keys "hello "; sleep 4
done
keys "~"; sleep 2
case_is "hold Delete over two words"; keys "alpha beta "; sleep 2; adb shell input swipe 496 1025 496 1025 1500; sleep 4
seen on-agent-later
report
}
[[ -n ${EDITOR_ONLY:-} ]] || typing
report
: >"$TYPED"
. .github/device-kb.sh
: >"$TYPED"
# An editor over the agent, which reported its status: raw keys at once.
types_as() { # INPUTTYPE WHAT
	local from now end
	from=$(date +%s%3N); end=$((from + 15000))
	while :; do
		now=$(date +%s%3N)
		if [[ $(adb shell dumpsys input_method | current) == "$1" ]]; then
			echo "CASE $2: $1 after $((now - from)) ms"; return
		fi
		((now < end)) || { echo "CASE $2: never $1"; return; }
	done
}
leave_vi() { row 32; sleep 1; host send "$block" text ":wq"; host send "$block" keys Enter; }
keys "hm "; sleep 1
host send "$block" keys Ctrl+g
types_as 0xa0091 "the agent opens vi in front"
seen on-agent-vi
keys "ihello"; sleep 3
adb exec-out screencap -p >"$out/agent-vi.png"
leave_vi
types_as 0x28001 "vi ends, the agent is back"
echo "CASE typed into vi without a space: $(tail -n1 "$work/note")"
# Down, the keyboard has nothing asked; up again, once.
adb shell input keyevent BACK; sleep 3
seen keyboard-down
host send "$block" keys Ctrl+g; sleep 8
seen keyboard-down-vi
adb shell input tap 270 400
types_as 0xa0091 "the keyboard opens over vi"
seen keyboard-up-vi
leave_vi
types_as 0x28001 "vi ends again"
host send "$block" keys Ctrl+e; sleep 6
seen vi-in-the-agents-own-group
leave_vi; sleep 3
# The same reader under a name that is no agent: every key at once.
host send "$block" keys Ctrl+d
sleep 3
cp "$work/bin/claude" "$work/bin/reader"
types "$work/bin/reader"
sleep 12
: >"$TYPED"
case_is "no agent: raw keys"; keys "wprld "; sleep 4
row 32; sleep 3
seen on-reader
report
