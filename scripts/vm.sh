#!/usr/bin/env bash
# The server itself, on Proxmox.   vm.sh install | test | start | stop | snapshot NAME | rollback NAME | undo
# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
wintest() {
  local a
  hdr "Windows: the test"
  a=$(ssh "${O[@]}" -o PubkeyAuthentication=no -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=${KEY}_known_hosts" "Administrator@$ADDRESS" hostname </dev/null 2>&1)
  grep -qi 'permission denied (publickey)' <<< "$a" && pass "SSH only accepts a key" || miss "SSH also accepts something else than a key"
  timeout 5 bash -c "exec 3<>/dev/tcp/$ADDRESS/3389" 2>/dev/null && miss "remote desktop answers" || pass "remote desktop is closed"
  run_admin care/test.ps1
}
case "${1:-}" in
install)
  [ -s "$KEY.pub" ] || stop "there is no key yet: ssh-keygen -t ed25519 -f $KEY"
  hdr "1/4 Check"; pve check || stop "nothing was changed"
  hdr "2/4 Download from Microsoft and Fedora (9 GB, only the first time)"; pve download || stop "Windows is not installed"
  hdr "3/4 Install (30 to 60 minutes)"; password "The password for Administrator"
  mkdir "$T/cd" "$T/cd/winlab"
  fill < "$ROOT/install/setup.ps1" > "$T/cd/winlab/setup.ps1"; cp "$ROOT/install/SetupComplete.cmd" "$T/cd/winlab/"; cp "$KEY.pub" "$T/cd/winlab/key.pub"; cp "$ROOT/install/autounattend.xml" "$T/cd/"
  { declare -p VM BRIDGE VLAN STORAGE; cat "$ROOT/install/pve.sh"; } > "$T/cd/pve.sh"
  # shellcheck disable=SC2016 # expands on the Proxmox host
  S=$(tar cz -C "$T/cd" . | ssh "${O[@]}" "$PVE" 'umask 077; d=$(mktemp -d /tmp/winlab.XXXXXX) && tar xz -C "$d" && echo "$d"' 2>/dev/null)
  [[ "$S" =~ ^/tmp/winlab\.[A-Za-z0-9]+$ ]] || stop "the files could not be sent to the Proxmox host"
  cleanup() { hdr "Deleting the disk with the password"; pve clean; }
  printf '%s\n' "$PW" | ssh "${O[@]}" "$PVE" "bash $S/pve.sh create $S" 2>&1 | hide > "$T/out"; unset PW; ended
  grep -q '^FAIL' "$T/out" && stop "Windows is not installed. To remove the VM: scripts/vm.sh undo"
  st=busy; t0=$SECONDS
  while [ $((SECONDS - t0)) -lt "${LIMIT:-5400}" ]; do
    sleep "${PAUSE:-60}"; { declare -p VM BRIDGE VLAN STORAGE; cat "$ROOT/install/pve.sh"; } | ssh "${O[@]}" "$PVE" 'bash -s -- state' 2>/dev/null | hide > "$T/out"
    st=$(sed -n 's/^STATE //p' "$T/out"); [ "$st" = "done" ] || [ "$st" = off ] && break
    printf '\r  %d minutes ' $(((SECONDS - t0) / 60))
  done; echo
  [ "$st" = "done" ] && pass "Windows is installed, after $(((SECONDS - t0) / 60)) minutes" || stop "Windows is not ready after $(((SECONDS - t0) / 60)) minutes"
  show
  hdr "4/4 Finish"; sleep "${PAUSE:-60}"; pve finish && cleanup() { :; }
  for _ in $(seq 40); do [ "$(win hostname </dev/null 2>/dev/null | tr -d '\r')" = DC01 ] && break; sleep "${PAUSE:-5}"; done
  wintest;;
test) awake; wintest;;
start | stop) hdr "The VM"; pve "$1";;
snapshot | rollback) [[ "${2:-}" =~ ^before_[a-z0-9_]+$ ]] || stop "give a name that starts with before_"; hdr "Snapshot"; pve "$1" "$2";;
undo) hdr "Remove the VM"; yes "This deletes the server and everything on it."; pve undo; rm -f "${KEY}_known_hosts";;
*) echo "use: install, test, start, stop, snapshot NAME, rollback NAME or undo"; exit 1;;
esac
verdict
