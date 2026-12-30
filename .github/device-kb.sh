# Sourced by device-type.sh: the same typing with the agent at work, its screen
# changing all the time, for Gboard and then for other keyboards.
sentence="i realy want this to wrok becuase teh keybord is slwo "
meant="i really want this to work because the keyboard is slow"
expects() { echo "{\"case\": \"$1\", \"typed\": \"$2\", \"meant\": \"$3\"}" >>"$TYPED"; }
busy() { # NAME SWIPES
	local k=$1
	expects "$k, busy: a sentence with typos" "$sentence" "$meant"; keys "$sentence"; sleep 5
	adb exec-out screencap -p >"$out/$k-typos.png"
	case_is "$k, busy: Enter"; keys "~"; sleep 3
	expects "$k, busy: a long sentence" "the quick brown fox jumps over the lazy dog and then it goes home again because it is late" "the quick brown fox jumps over the lazy dog and then it goes home again because it is late"
	keys "the quick brown fox jumps over the lazy dog and then it goes home again because it is late "; sleep 5
	case_is "$k, busy: Enter again"; keys "~"; sleep 3
	case_is "$k, busy: a suggestion for the last word"; keys "good mornin"; sleep 3
	adb exec-out screencap -p >"$out/$k-strip.png"
	adb shell input swipe ${STRIPX:-268} $STRIPY ${STRIPX:-268} $STRIPY 90; sleep 3; keys "to you "; sleep 3
	adb exec-out screencap -p >"$out/$k-picked.png"
	case_is "$k, busy: Enter after it"; keys "~"; sleep 3
	case_is "$k, busy: three letters deleted and typed again"; keys "alpha beyxz"; sleep 1
	for _ in 1 2 3; do adb shell input tap $DELETE; done; keys "ta "; sleep 3
	case_is "$k, busy: a word, then Esc in the key row"; keys "word"; sleep 1; row 32; sleep 3
	case_is "$k, busy: a word, then Enter at once"; keys "send~"; sleep 3
	if [[ -n $2 ]]; then
		expects "$k, busy: swiped" "hello how are you" "hello how are you"
		for w in hello how are you; do glide $w; sleep 1.5; done; sleep 3
		adb exec-out screencap -p >"$out/$k-swiped.png"
		case_is "$k, busy: Enter after swiping"; keys "~"; sleep 3
	fi
	seen "$k-busy"
}
slow() { # NAME: as a person types, a key every quarter second
	local i cmd=''
	expects "$1, busy, slow: a sentence with typos" "$sentence" "$meant"
	for ((i = 0; i < ${#sentence}; i++)); do cmd+="input tap $(at "${sentence:i:1}"); sleep 0.2; "; done
	adb shell "$cmd"; sleep 4
	case_is "$1, busy: Enter after slow typing"; keys "~"; sleep 3
}
# Finds a keyboard's keys: taps a grid, each tap closed by Esc from the key row, and reads what came.
calibrate() { # NAME
	local top n x y cmd
	top=$(adb shell dumpsys window | tr -d '\r' | grep -oE 'type=ime[^\n]*frame=\[0,[0-9]+\]\[[0-9]+,[0-9]+\]' | grep -oE 'frame=\[0,[0-9]+' | cut -d, -f2 | sort -n | uniq -c | sort -rn | awk '$2 > 300 {print $2; exit}')
	[[ -n $top ]] || { echo "CASE $1: FAIL, no keyboard on the screen"; return 1; }
	ROWY=$((top - 27)) STRIPY=$((top + 30))
	echo "$1: keyboard from $top"
	probe() { # x y pairs on stdin
		cmd=''
		: >"$work/probes"
		while read -r x y; do echo "$x $y" >>"$work/probes"; cmd+="input tap $x $y; input tap 32 $ROWY; "; done
		n=$(wc -l <"$TYPED"); adb shell "$cmd"; sleep 2
		tail -n +$((n + 1)) "$TYPED" >"$work/read"
	}
	adb shell input tap 32 $ROWY; sleep 1
	for ((y = top + 8; y < 1190; y += 14)); do echo "280 $y"; done | probe
	python3 -I - "$work" <<'EOF' || { echo "CASE $1: FAIL, keys not found"; return 1; }
import json, re, sys
w = sys.argv[1]
probes = [tuple(map(int, l.split())) for l in open(w + "/probes")]
sent = re.sub(r"\x1b\[[0-9;]*[A-Z~]", "?", "".join(json.loads(l)[1] for l in open(w + "/read"))).split("\x1b")
got = {}
for (x, y), s in zip(probes, sent):
    s = s.lower()
    r = next((i for i, row in enumerate(("qwertyuiop", "asdfghjkl", "zxcvbnm", " ")) if len(s) == 1 and s in row), None)
    if r is not None: got.setdefault(r, []).append(y)
print("rows", got, "taps", len(probes), "answers", len(sent) - 1, file=sys.stderr)
ys = [sum(got[r]) // len(got[r]) for r in range(4)]
open(w + "/rows", "w").write(" ".join(map(str, ys)))
EOF
	read -r r1 r2 r3 r4 <"$work/rows"
	{ for ((x = 14; x < 540; x += 17)); do echo "$x $r1"; done
		for ((x = 36; x < 506; x += 17)); do echo "$x $r2"; done
		for ((x = 92; x < 452; x += 17)); do echo "$x $r3"; done; } | probe
	python3 -I - "$work" $r4 <<'EOF' || { echo "CASE $1: FAIL, letters not found"; return 1; }
import json, re, sys
w = sys.argv[1]
probes = [tuple(map(int, l.split())) for l in open(w + "/probes")]
sent = re.sub(r"\x1b\[[0-9;]*[A-Z~]", "?", "".join(json.loads(l)[1] for l in open(w + "/read"))).split("\x1b")
got = {}
for (x, y), s in zip(probes, sent):
    s = s.lower()
    if len(s) == 1 and s.isalpha(): got.setdefault(s, []).append((x, y))
keys = {c: (sum(p[0] for p in v) // len(v), v[0][1]) for c, v in got.items()}
missing = set("abcdefghijklmnopqrstuvwxyz") - set(keys)
print("keys", len(keys), "missing", sorted(missing), file=sys.stderr)
if missing: sys.exit(1)
with open(w + "/map", "w") as f:
    for c, (x, y) in keys.items(): f.write(f"{c} {x} {y}\n")
EOF
	SPACE="280 $r4" ENTER="505 $r4" DELETE="505 $r3"
	declare -gA KEY=()
	while read -r c x y; do KEY[$c]="$x $y"; done <"$work/map"
	KEY[' ']=$SPACE KEY['~']=$ENTER
	at() { echo "${KEY[$1]}"; }
}
keyboard() { # NAME ID SWIPES
	adb shell ime enable "$2"; adb shell ime set "$2"; sleep 6
	adb shell input tap 270 300; sleep 5
	adb exec-out screencap -p >"$out/$1.png"
	calibrate "$1" || { adb exec-out screencap -p >"$out/$1-failed.png"; return; }
	host send "$block" keys Ctrl+w; sleep 2
	busy "$1" "$3"
	slow "$1"
	host send "$block" keys Ctrl+w; sleep 2
}
gboard=$(adb shell settings get secure default_input_method | tr -d '\r')
host send "$block" keys Ctrl+w; sleep 2
busy gboard swipes
host send "$block" keys Ctrl+w; sleep 2
adb root; sleep 5; adb wait-for-device; adb forward tcp:7878 tcp:7878
curl -fsSL -o heli.apk https://github.com/HeliBorg/HeliBoard/releases/download/v4.2/HeliBoard_4.2-release.apk
curl -fsSL -o ask.apk https://f-droid.org/repo/com.menny.android.anysoftkeyboard_8175.apk
echo "69b2b2fb349934371b1ed2d3569541cc0bda987f8aaf5eb5f5b157961f76de86  heli.apk
daa95017e673f8f533fbcfa6839673ad76d66f1ad17f288d2220f751fcc258a6  ask.apk" | sha256sum -c
adb install -g heli.apk; adb install -g ask.apk
p=com.menny.android.anysoftkeyboard d=/data/data/com.menny.android.anysoftkeyboard/shared_prefs
printf "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map><boolean name=\"settings_key_gesture_typing\" value=\"true\" /></map>\n" >"$work/ask.xml"
adb push "$work/ask.xml" /data/local/tmp/ask.xml >/dev/null
adb shell "mkdir -p $d; cp /data/local/tmp/ask.xml $d/${p}_preferences.xml; u=\$(stat -c %u /data/data/$p); chown -R \$u:\$u $d; restorecon -R $d"
adb shell ime list -a -s
keyboard heliboard helium314.keyboard/.latin.LatinIME ''
STRIPX=175
keyboard anysoft $p/.SoftKeyboard swipes
STRIPX=268
adb shell ime set "$gboard"; sleep 6
. .github/device-keys.sh
report
