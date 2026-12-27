#!/bin/bash
# windows-watch: tells when the Windows lab server needs updates or new virus definitions.
# Only reads and sends a message, it never installs, restarts or deletes anything. Runs on the Proxmox host.
# The newest version comes from the public list of Microsoft, the installed version from Windows through the guest agent.
#   windows-watch.sh run | show | test
# The settings file holds V (number of the VM), NAME, NTFY_URL and NTFY_TOKEN. Keep it readable for root only.
S=${WW_STATE:-/var/lib/windows-watch}; CONF=${WW_CONF:-/etc/windows-watch.conf}
PAGE=https://learn.microsoft.com/en-us/windows/release-health/windows-server-release-info
HOW='On the laptop: scripts/care.sh'
mode=${1:-run}; now=${WW_NOW:-$(date +%s)}; umask 077; mkdir -p "$S"
# shellcheck source=/dev/null
source "$CONF" || exit 1
notify() {
  if [ "$mode" = show ]; then echo "INFO it would send: $1"; return 0; fi
  local c; c=$(curl -s -m 15 -o /dev/null -w '%{http_code}' -K - -H "Title: $1" -H "Priority: $2" -H "Tags: $3" -d "$4" "$NTFY_URL" <<< "header = \"Authorization: Bearer $NTFY_TOKEN\"")
  [ "$c" = 200 ] || { logger -t windows-watch "ntfy send failed (HTTP $c)"; return 1; }
}
note() { [ "$mode" = show ] || printf '%s\n' "$2" > "$S/$1"; }  # an empty note means: nothing going on
get() { cat "$S/$1" 2>/dev/null; }
fails() {  # one message at the third day in a row
  local n; n=$(($(get "$1.fail") + 1)); note "$1.fail" $n; [ $n -eq 3 ] && notify "LAB ALERT - windows-watch cannot check" high warning "$2"; return 0
}
due() { local l; l=$(get "$1.sent"); [ -z "$l" ] || [ $((now - l)) -ge 600000 ]; }  # again after a week
if [ "$mode" = test ]; then notify "windows-watch test" default test_tube "The Windows update alert works. Nothing to do." && echo "PASS a test message is sent" || echo "FAIL the test message could not be sent"; exit; fi

latest=$(curl -fsSL -m 60 --proto '=https' "$PAGE" | python3 -c '
import html, re, sys
best = None; n = 0
for row in re.findall(r"<tr.*?</tr>", sys.stdin.read(), re.S | re.I):
    t = " ".join(html.unescape(re.sub(r"<[^>]+>", " ", row)).split())
    m = re.search(r"\b\d{4}-\d{2} (B|OOB)\b.*?(\d{4}-\d{2}-\d{2}).*?\b26100\.(\d{4,6})\b.*?KB ?(\d{7})", t)
    if m: n += 1; best = max(best or (0,), (int(m[3]), m[2], "KB" + m[4]))
if n >= 5 and best[0] >= 34034: print(*best)' 2>/dev/null)
if [ -n "$latest" ]; then note latest.fail ''; note latest "$latest"; echo "PASS newest at Microsoft: 26100.${latest%% *} (${latest#* })"
else echo "FAIL the list of Microsoft could not be read"; fails latest "The list of Windows updates could not be read three days in a row"; latest=$(get latest); fi

on=0; [ "$(qm config "$V" 2>/dev/null | sed -n 's/^name: //p')" = "$NAME" ] || { echo "FAIL VM $V is not $NAME"; exit 0; }
if qm status "$V" | grep -q running; then
  on=1
  q='$v = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion"; $m = Get-MpComputerStatus; "VERSION $($v.UBR) $([DateTimeOffset]::new($m.AntivirusSignatureLastUpdated).ToUnixTimeSeconds())"'
  r=$(qm guest exec "$V" --timeout 90 -- powershell.exe -NoProfile -EncodedCommand "$(iconv -t UTF-16LE <<< "$q" | base64 -w0)" 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin).get("out-data", ""))' 2>/dev/null | tr -d '\r' | sed -n 's/^VERSION //p')
  if [[ "$r" =~ ^[0-9]+\ [0-9]+$ ]]; then note vm.fail ''; note installed "$r"; echo "PASS Windows answers: 26100.${r% *}, virus definitions $(((now - ${r#* }) / 86400)) days old"
  else echo "FAIL Windows does not tell its version"; fails vm "Windows (VM $V) runs but did not tell its version three days in a row"; r=$(get installed); fi
else r=$(get installed); echo "INFO Windows is switched off, its last known version is used"; fi
[ -n "$r" ] || exit 0

if [ -n "$latest" ] && [ "${r% *}" -lt "${latest%% *}" ]; then
  echo "INFO Windows needs an update"
  if due update; then notify "Windows update needed - $NAME" high "arrow_up,warning" "Installed: 26100.${r% *}
New: 26100.${latest%% *} (${latest#* })
$HOW update" && note update.sent "$now"; fi
elif [ -n "$latest" ]; then
  echo "PASS Windows is up to date"
  [ -n "$(get update.sent)" ] && notify "Updated - $NAME" default white_check_mark "Windows is up to date: 26100.${r% *}" && note update.sent ''
fi
if [ $on = 1 ]; then
  age=$(((now - ${r#* }) / 86400))
  if [ $age -ge 7 ]; then
    echo "INFO the virus definitions are $age days old"
    if due scanner; then notify "Virus definitions $age days old - $NAME" default shield "Takes about 5 minutes, the firewall stays closed.
$HOW scanner" && note scanner.sent "$now"; fi
  else echo "PASS the virus definitions are new enough"; note scanner.sent ''; fi
fi
exit 0
