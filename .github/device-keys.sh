# Gboard's keys on the 540x1200 test screen.
ROWY=732 STRIPY=793 DELETE="496 1025"
at() {
	local row=qwertyuiop x
	case $1 in
	[qwertyuiop]) x=${row%%"$1"*}; echo $((30 + 53 * ${#x} + ${#x} / 3)) 868 ;;
	[asdfghjkl]) row=asdfghjkl; x=${row%%"$1"*}; echo $((56 + 53 * ${#x} + ${#x} / 4)) 946 ;;
	[zxcvbnm]) row=zxcvbnm; x=${row%%"$1"*}; echo $((109 + 53 * ${#x} + ${#x} / 3)) 1023 ;;
	' ') echo 296 1098 ;;
	'.') echo 429 1098 ;;
	'~') echo 496 1098 ;; # Enter
	esac
}
