#!/usr/bin/env bash
# Entra Cloud Sync: only the people in Staff, without passwords.   sync.sh prepare | open | close | names | names-back | test
# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
GRAPH=https://graph.microsoft.com/v1.0
# The enhanced security of the old browser, for Administrator himself. 0 only during the sign-in, 1 is normal
browser() { quick '$k = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings\ZoneMap"; if (-not (Test-Path $k)) { [void](New-Item $k -Force) }; Set-ItemProperty $k -Name IEHarden -Value '"$1"' -Type DWord; "HARDEN $((Get-ItemProperty $k).IEHarden)"' | grep -q "^HARDEN $1"; }
synced() { azq rest --method get --url "$GRAPH/users?\$select=onPremisesSyncEnabled&\$top=999" --query 'length(value[?onPremisesSyncEnabled])' -o tsv; }
awake; member; [ "${1:-}" = close ] || azlogin
case "${1:-}" in
prepare)
  hdr "1/4 Block taking over accounts, before anything can sync"
  u=$GRAPH/directory/onPremisesSynchronization; f='value[0].features.[blockSoftMatchEnabled, blockCloudObjectTakeoverThroughHardMatchEnabled]'
  id=$(azq rest --method get --url "$u" --query 'value[0].id' -o tsv); [ -n "$id" ] || { azwhy; stop "Entra did not show its sync settings, nothing was changed"; }
  a=$(azq rest --method get --url "$u" --query "$f" -o tsv | tr '\t\n' '  ')
  if [ "${a,,}" != "true true " ]; then
    azq rest --method patch --url "$u/$id" --headers Content-Type=application/json --body '{"features":{"blockSoftMatchEnabled":true,"blockCloudObjectTakeoverThroughHardMatchEnabled":true}}' >/dev/null || azwhy
    for _ in 1 2 3 4 5 6; do a=$(azq rest --method get --url "$u" --query "$f" -o tsv | tr '\t\n' '  '); [ "${a,,}" = "true true " ] && break; sleep "${PAUSE:-10}"; done
  fi
  [ "${a,,}" = "true true " ] && pass "soft match and hard match are both blocked" || stop "the protection is not on, so nothing was installed"
  hdr "2/4 The installer from Microsoft"
  curl -fsSL -m 1800 --retry 3 --proto '=https' --proto-redir '=https' -o "$T/sync.exe" "https://download.msappproxy.net/Subscription/$TENANT/Connector/provisioningAgentInstaller" 2>/dev/null
  [ "$(head -c 2 "$T/sync.exe" 2>/dev/null)" = MZ ] && pass "downloaded" || stop "the download did not work, nothing was installed"
  h=$(sha256sum < "$T/sync.exe" | cut -d' ' -f1)
  hdr "3/4 Snapshot"; pve snapshot before_sync || stop "no snapshot, so nothing was installed"
  hdr "4/4 Install the agent, not signed in (up to 12 minutes)"
  send scripts/as-system.ps1; send hybrid/sync/install.ps1 "HASH=$h"; put "$T/sync.exe" sync.exe || { wipe; stop "the installer could not be sent to Windows"; }
  as_system install.ps1; wipe; grep -q '^READY' "$T/out" || stop "the agent is not ready. To go back: scripts/vm.sh rollback before_sync"
  restart && domain_awake;;
open)  # the sign-in needs a person and a window. It is only reachable through an SSH tunnel, and closes by itself after an hour
  hdr "Open the desktop for the sign-in"
  send hybrid/sync/desktop-close.ps1; send scripts/as-system.ps1; send hybrid/sync/desktop-open.ps1; as_system desktop-open.ps1
  grep -q '^READY' "$T/out" || { as_system desktop-close.ps1; wipe; stop "the desktop is not opened"; }
  browser 0 || miss "the browser protection is still on, so the sign-in page can stay white"
  printf '\n  Tunnel:  ssh -i %s -N -L 127.0.0.1:33890:127.0.0.1:3389 Administrator@%s\n  Then connect remote desktop to 127.0.0.1:33890. The steps are in docs/hybrid.md\n  Ready? scripts/sync.sh close\n' "$KEY" "<address of the server>";;
close)
  hdr "Close the desktop"; run_system hybrid/sync/desktop-close.ps1
  browser 1 && pass "the browser protection is on again" || miss "the browser protection of Administrator is still off"
  hdr "The agent"; run_system hybrid/sync/state.ps1;;
names | names-back)  # .internal cannot be a sign-in name in Entra, so the people get the name of the directory
  hdr "1/4 Will Entra accept it?"
  new=$(azq ad signed-in-user show --query userPrincipalName -o tsv); new=${new##*@}; new=${new,,}
  [[ $new =~ ^[a-z0-9-]+\.onmicrosoft\.com$ ]] || stop "the name of your directory could not be read, nothing was changed"
  n=$(azq rest --method get --url "$GRAPH/organization?\$select=verifiedDomains" --query "length(value[0].verifiedDomains[?name=='$new'])" -o tsv); [ "$n" = 1 ] && pass "Entra knows this name" || stop "Entra does not know this name, nothing was changed"
  n=$(azq rest --method get --url "$GRAPH/directory/onPremisesSynchronization" --query 'value[0].features.synchronizeUpnForManagedUsersEnabled' -o tsv); [ "${n,,}" = true ] && pass "Entra follows changed sign-in names" || stop "Entra does not follow changed sign-in names, nothing was changed"
  before=$(synced); [ "$before" = 25 ] && pass "25 people are synced" || stop "${before:-no} people are synced, expected 25. Nothing was changed"
  hdr "2/4 Snapshot"; pve snapshot before_names || stop "no snapshot, so nothing was changed"
  hdr "3/4 The names in the domain"; [ "$1" = names ] && x=$new || x=internal
  run_system hybrid/sync/names.ps1 "NEW=$x"; grep -q '^READY' "$T/out" || stop "not all names were changed. To go back: scripts/sync.sh names-back"
  hdr "4/4 Wait until Entra has them (up to 30 minutes)"; t0=$SECONDS
  while [ "$x" != internal ]; do
    n=$(azq rest --method get --url "$GRAPH/users?\$select=userPrincipalName,onPremisesSyncEnabled&\$top=999" --query "length(value[?onPremisesSyncEnabled && ends_with(userPrincipalName, '@$new')])" -o tsv)
    [ "$n" = 25 ] && { pass "all 25 people have the new name in Entra"; break; }
    [ $((SECONDS - t0)) -gt "${LIMIT:-1800}" ] && { miss "${n:-0} of 25 people have the new name in Entra. The domain is right, so run this again later"; break; }
    sleep "${PAUSE:-30}"
  done
  [ "$(synced)" = 25 ] && pass "still 25 people, nobody was made twice or deleted" || miss "the number of people changed";;
test)
  hdr "The agent"; run_system hybrid/sync/state.ps1
  a=$(azq rest --method get --url https://graph.microsoft.com/beta/onPremisesPublishingProfiles/provisioning/agents --query 'value[].status' -o tsv | sort -u | tr '\n' ' '); [ "$a" = "active " ] && pass "Entra sees the agent as active" || miss "Entra sees the agent as: ${a:-nothing}"
  hdr "The people in Entra"
  azq rest --method get --url "$GRAPH/users?\$select=id,userPrincipalName,onPremisesSyncEnabled,onPremisesDistinguishedName,onPremisesSamAccountName,onPremisesProvisioningErrors&\$top=999" > "$T/u"
  azq rest --method get --url "$GRAPH/organization?\$select=onPremisesLastPasswordSyncDateTime" > "$T/o"
  azq rest --method get --url "$GRAPH/directoryRoles?\$expand=members" > "$T/r"
  python3 -I "$ROOT/hybrid/sync/proof.py" "$T" > "$T/out"; ended;;
*) echo "use: prepare, open, close, names, names-back or test"; exit 1;;
esac
verdict
