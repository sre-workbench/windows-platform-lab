# shellcheck shell=bash
# Shared by all scripts in this folder: settings, messages, and a safe way to run a script inside Windows.
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CONF=${LAB_CONF:-$ROOT/lab.conf}
G=$'\e[1;32m'; R=$'\e[1;31m'; Y=$'\e[1;33m'; C=$'\e[1;36m'; X=$'\e[0m'; bad=0
hdr() { printf '\n%s== %s ==%s\n' "$C" "$1" "$X"; }
pass() { printf '  %sPASS%s %s\n' "$G" "$X" "$1"; }
info() { printf '  %sINFO%s %s\n' "$Y" "$X" "$1"; }
miss() { printf '  %sFAIL%s %s\n' "$R" "$X" "$1"; bad=1; }
stop() { miss "$1"; exit 1; }
verdict() { if [ "$bad" = 0 ]; then printf '\n%sALL PASS%s\n' "$G" "$X"; else printf '\n%sNOT ALL PASS%s\n' "$R" "$X"; exit 1; fi; }
[ -f "$CONF" ] || stop "copy lab.conf.example to lab.conf first"
# shellcheck source=/dev/null
. "$CONF"
T=$(mktemp -d); chmod 700 "$T"
cleanup() { :; }  # a script can put its own way back here, it also runs after an error or Ctrl+C
trap 'cleanup; rm -rf "${T:?}"' EXIT; trap 'exit 1' INT TERM HUP

# IDs, directory names, MAC addresses and IP addresses never reach the screen
hide() { sed -uE 's/[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}/<id>/g; s/[A-Za-z0-9-]+\.onmicrosoft\.com/<directory>/g; s/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/<mac>/g; s/[0-9]{1,3}(\.[0-9]{1,3}){3}/x.x.x.x/g'; }
show() { local k t; while read -r k t; do case "$k" in PASS) pass "$t";; FAIL) miss "$t";; INFO) info "$t";; esac; done < "$T/out"; }
fill() {  # puts the settings into a script. Some values are only known later, so more can be given: NAME=value
  local s=() p; for p in "ADDRESS=$ADDRESS" "PREFIX=$PREFIX" "GATEWAY=$GATEWAY" "MINBUILD=$MINBUILD" "CLOSED=$CLOSED" "NOW=$(date +%s)" "$@"; do s+=(-e "s|@${p%%=*}@|${p#*=}|g"); done; sed "${s[@]}"
}

O=(-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15)
OW=("${O[@]}" -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=${KEY}_known_hosts" -o IdentitiesOnly=yes -i "$KEY")
win() { ssh "${OW[@]}" "Administrator@$ADDRESS" "$@"; }
# One short piece of PowerShell. Encoded, so that no quote or dollar sign can change on the way.
quick() { win "powershell -NoProfile -EncodedCommand $(iconv -t UTF-16LE <<< "$1" | base64 -w0)" </dev/null 2>/dev/null | tr -d '\r' | hide; }
awake() { [ "$(win hostname </dev/null 2>/dev/null | tr -d '\r')" = DC01 ] || stop "Windows does not answer, nothing was changed. Is it on? scripts/vm.sh start"; }
member() { [ "$(win '(Get-CimInstance Win32_ComputerSystem).Domain' </dev/null 2>/dev/null | tr -d '\r\n')" = "$DOMAIN" ] || stop "this server is not in $DOMAIN, nothing was changed"; }
W='C:\Windows\winlab'
put() {  # local file, name in Windows: sends it and compares the checksum
  local a b; quick "New-Item $W -ItemType Directory -Force | Out-Null" >/dev/null
  scp -q "${OW[@]}" "$1" "Administrator@$ADDRESS:C:/Windows/winlab/$2" </dev/null >/dev/null 2>&1 || return 1
  a=$(sha256sum < "$1" | cut -d' ' -f1); b=$(quick "(Get-FileHash $W\\$2).Hash" | tr -d '\n ')
  [ "${b,,}" = "$a" ]
}
send() {  # a script of this repository, filled in: file, extra values
  local f=$1; shift; fill "$@" < "$ROOT/$f" > "$T/send.ps1"; put "$T/send.ps1" "$(basename "$f")" || { wipe; stop "$f could not be sent to Windows"; }
}
wipe() { quick "Remove-Item $W -Recurse -Force" >/dev/null; }
ended() { show; grep -qE '^(END|FAIL)' "$T/out" || miss "this step did not finish"; }
as_admin() { win "& $W\\$(basename "$1") ${2:-}" </dev/null 2>/dev/null | tr -d '\r' | hide > "$T/out"; ended; }
# An SSH key gives no proof of identity for the domain. SYSTEM on a domain controller has it, so scripts that write policies or read other parts of the domain run as SYSTEM.
as_system() { win "& $W\\as-system.ps1 $(basename "$1")" </dev/null 2>/dev/null | tr -d '\r' | hide > "$T/out"; ended; }
run_admin() { send "$@"; as_admin "$1"; wipe; }
run_system() { send scripts/as-system.ps1; send "$@"; as_system "$1"; wipe; }

pve() {  # install/pve.sh on the Proxmox host. Settings go in front of it.
  { declare -p VM BRIDGE VLAN STORAGE; cat "$ROOT/install/pve.sh"; } | ssh "${O[@]}" "$PVE" "bash -s -- $*" 2>&1 | tr -d '\r' | hide > "$T/out"
  ended; ! grep -q '^FAIL' "$T/out" && grep -q '^END' "$T/out"
}
boot() { quick '(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.Ticks' | grep -E '^[0-9]+$'; }
restart() {  # restarts Windows and waits until it is really back, not only until SSH answers
  local b n t0=$SECONDS; b=$(boot); [ -n "$b" ] || { miss "Windows did not answer, so it is not restarted"; return 1; }
  win 'shutdown /r /t 3' </dev/null >/dev/null 2>&1
  while :; do
    sleep "${PAUSE:-20}"; n=$(boot); [ -n "$n" ] && [ "$n" != "$b" ] && break
    [ $((SECONDS - t0)) -gt "${LIMIT:-2700}" ] && { miss "Windows did not come back with SSH"; return 1; }
  done
  pass "Windows is back after the restart"
}
domain_awake() {
  quick '$i = 0; while ($i -lt 60 -and @(Get-SmbShare | Where-Object Name -in SYSVOL, NETLOGON).Count -lt 2) { Start-Sleep 5; $i++ }; try { [void](Get-ADDomain); "READY" } catch { "NO" }' | grep -q '^READY' &&
    pass "the domain answers" || { miss "the domain does not answer"; return 1; }
}
password() {  # asks for a password twice, without showing it. The result is in PW
  local a; read -rs -p "  $1 (from your password manager, at least 20 characters): " PW </dev/tty; echo
  read -rs -p "  The same again: " a </dev/tty; echo
  [ "$PW" = "$a" ] && [ ${#PW} -ge 20 ] || { unset PW; stop "not the same, or too short. Nothing was changed"; }
}
yes() { local a; read -r -p "  $1 Type yes to go on: " a </dev/tty; [ "$a" = yes ] || stop "stopped, nothing was changed"; }

# Azure: only the answer, without warnings
azq() { az "$@" --only-show-errors </dev/null 2>"$T/azerr" | tr -d '\r'; }
azwhy() { grep -vE '^[[:space:]]*$' "$T/azerr" 2>/dev/null | hide | sed -E 's/[^ ]+@[^ ]+/<account>/g' | head -n 3 | cut -c1-300 | while read -r l; do info "$l"; done; }
azlogin() {
  command -v az >/dev/null && SUB=$(azq account show --query id -o tsv) && [ -n "$SUB" ] || stop "not logged in to Azure, run: az login"
  # shellcheck disable=SC2034 # used by the scripts that load this file
  TENANT=$(azq account show --query tenantId -o tsv)
  # shellcheck disable=SC2034
  SCOPE=/subscriptions/$SUB
}
