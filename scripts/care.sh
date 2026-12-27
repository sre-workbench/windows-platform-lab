#!/usr/bin/env bash
# Care by hand, because this server has no road to the internet.   care.sh update | scanner
# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
road() {  # what Windows can really reach counts, not what the firewall page says
  # shellcheck disable=SC2016 # PowerShell
  quick '$c = New-Object Net.Sockets.TcpClient; try { if ($c.ConnectAsync("github.com", 443).Wait(5000) -and $c.Connected) { "open" } else { "closed" } } catch { "closed" }' | grep -E '^(open|closed)$'
}
firewall() {
  local a
  while :; do
    read -r -p "  Make the internet $1 for this server in your firewall, then press Enter (or type stop): " a </dev/tty
    [ "$a" = stop ] && return 1; [ "$(road)" = "$1" ] && return 0; info "it is not $1 yet"
  done
}
round() {  # one round of updates. 0: maybe more, 1: problem, 2: nothing left
  local t0=$SECONDS last="" k t
  send care/updates.ps1
  # shellcheck disable=SC2016 # PowerShell
  quick 'Copy-Item C:\Windows\winlab\updates.ps1 C:\Windows\winlab-update.ps1 -Force; Remove-Item C:\Windows\winlab-update.txt -Force -ErrorAction SilentlyContinue
$a = New-ScheduledTaskAction -Execute powershell.exe -Argument "-NoProfile -ExecutionPolicy Bypass -File C:\Windows\winlab-update.ps1"
Register-ScheduledTask winlab-update -Action $a -User SYSTEM -RunLevel Highest -Force | Out-Null; Start-ScheduledTask winlab-update; "STARTED"' | grep -q '^STARTED' || { miss "the updates could not be started"; return 1; }
  wipe
  while :; do
    sleep "${PAUSE:-30}"; quick 'Get-Content C:\Windows\winlab-update.txt' > "$T/u"; grep -q '^END' "$T/u" && break
    last=$(sed -n 's/^STAGE //p' "$T/u" | tail -n 1); printf '\r  %s, %d minutes      ' "${last:-searching}" $(((SECONDS - t0) / 60))
    [ $((SECONDS - t0)) -gt "${LIMIT:-9000}" ] && { echo; miss "this takes too long"; return 1; }
  done; echo
  while read -r k t; do case "$k" in DONE) pass "$t";; FAILED | ERROR) miss "$t";; SKIP) info "left out, optional: $t";; esac; done < "$T/u"
  grep -qE '^(FAILED|ERROR)' "$T/u" && return 1
  if grep -q '^REBOOT' "$T/u"; then restart || return 1; return 0; fi
  grep '^FOUND' "$T/u" | grep -vqE 'Security Intelligence|Malicious Software' && return 0; return 2
}
awake
case "${1:-}" in
update)
  SN=before_update_$(date +%Y%m%d); hdr "1/4 Snapshot"; pve snapshot "$SN" || stop "no snapshot, so no updates"
  hdr "2/4 Open the firewall"
  cleanup() { printf '\n  %sIMPORTANT: close the internet for this server again in your firewall%s\n' "$R" "$X"; }
  firewall open || stop "stopped, nothing was installed"; pass "Windows can reach the update servers"
  hdr "3/4 Updates (1 to 2 hours)"
  for n in 1 2 3 4 5 6; do echo "  Round $n"; round; x=$?; [ $x = 1 ] && { info "to go back: scripts/vm.sh rollback $SN"; break; }; [ $x = 2 ] && { pass "there are no more updates"; break; }; done
  run_admin care/state.ps1
  hdr "4/4 Close the firewall"; firewall closed && { cleanup() { :; }; pass "other websites are closed again"; } || miss "the firewall is still open";;
scanner)  # the laptop downloads, Windows checks the signature of Microsoft. The firewall stays closed
  hdr "New virus definitions"
  curl -fsSL -m 1800 --retry 3 --proto '=https' --proto-redir '=https' -o "$T/mpam-fe.exe" 'https://go.microsoft.com/fwlink/?LinkID=121721&arch=x64' && [ "$(stat -c %s "$T/mpam-fe.exe")" -gt "${MINSIZE:-50000000}" ] || stop "the download from Microsoft did not work"
  h=$(sha256sum < "$T/mpam-fe.exe" | cut -d' ' -f1); put "$T/mpam-fe.exe" mpam-fe.exe || { wipe; stop "the file could not be sent to Windows"; }
  send care/scanner.ps1; as_admin scanner.ps1 "$h"; wipe;;
*) echo "use: update or scanner"; exit 1;;
esac
verdict
