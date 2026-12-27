#!/usr/bin/env bash
# Azure Arc: Azure can see this server, but cannot change it.   arc.sh connect | remove
# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
APP=""; APPOBJ=""; SP=""
API=api-version=2024-07-10
cleanup() {  # the temporary sign-in goes away, whatever happened before
  [ -n "$APP" ] || return 0
  local left=""
  [ -n "$SP" ] && azq role assignment delete --assignee "$SP" --scope "$SCOPE/resourceGroups/$AZURE_GROUP" >/dev/null
  for _ in 1 2 3; do azq ad app delete --id "$APP" >/dev/null; sleep "${PAUSE:-3}"; left=$(azq ad app list --app-id "$APP" --query 'length(@)' -o tsv); [ "$left" = 0 ] && break; done
  [ -n "$APPOBJ" ] && azq rest --method delete --url "https://graph.microsoft.com/v1.0/directory/deletedItems/$APPOBJ" >/dev/null
  [ "$left" = 0 ] && pass "the temporary sign-in is deleted in Azure" || miss "delete it by hand: Entra admin center, App registrations, winlab-arc-temporary"
  APP=""
}
awake; azlogin; M="$SCOPE/resourceGroups/$AZURE_GROUP/providers/Microsoft.HybridCompute/machines/DC01"
case "${1:-}" in
connect)
  member; read -r -a TAGS <<< "$AZURE_TAGS"
  yes "This connects DC01 to your Azure subscription, in the group $AZURE_GROUP. No paid service is switched on."
  hdr "1/6 The installer from Microsoft"
  curl -fsSL -m 1800 --retry 3 --proto '=https' --proto-redir '=https' -o "$T/arc.msi" https://aka.ms/AzureConnectedMachineAgent && [ "$(stat -c %s "$T/arc.msi")" -gt "${MINSIZE:-50000000}" ] || stop "the download did not work, nothing was changed"
  h=$(sha256sum < "$T/arc.msi" | cut -d' ' -f1); pass "downloaded"
  hdr "2/6 Snapshot"; pve snapshot before_arc || stop "no snapshot, so nothing was changed"
  hdr "3/6 Install the agent and lock it, not connected yet"
  send hybrid/arc/install.ps1 "HASH=$h"; send hybrid/arc/secret.ps1; send scripts/as-system.ps1; put "$T/arc.msi" arc.msi || { wipe; stop "the installer could not be sent to Windows"; }
  as_system install.ps1; grep -q '^READY' "$T/out" || { wipe; stop "the agent is not ready, so nothing was connected. To take it off again: scripts/arc.sh remove"; }
  hdr "4/6 Azure: the services and the group"
  for a in Microsoft.HybridCompute Microsoft.GuestConfiguration Microsoft.HybridConnectivity; do azq provider register -n $a --wait >/dev/null; [ "$(azq provider show -n $a --query registrationState -o tsv)" = Registered ] && pass "$a is on" || { azwhy; wipe; stop "$a could not be switched on"; }; done
  [ "$(azq group create -n "$AZURE_GROUP" -l "$AZURE_REGION" --tags "${TAGS[@]}" --query properties.provisioningState -o tsv)" = Succeeded ] && pass "the group is ready" || { azwhy; wipe; stop "the group could not be made"; }
  hdr "5/6 A temporary sign-in: one hour, one group, only for connecting"
  a=$(azq ad app create --display-name winlab-arc-temporary --query '[appId, id]' -o tsv | tr '\n\t' '  '); read -r APP APPOBJ <<< "$a"; [ -n "$APP" ] || { azwhy; wipe; stop "the temporary sign-in could not be made"; }
  SP=$(azq ad sp create --id "$APP" --query id -o tsv); [ -n "$SP" ] || { azwhy; wipe; stop "the temporary sign-in could not be made"; }
  for a in 1 2 3 4 5 6; do azq role assignment create --assignee-object-id "$SP" --assignee-principal-type ServicePrincipal --role "Azure Connected Machine Onboarding" --scope "$SCOPE/resourceGroups/$AZURE_GROUP" >/dev/null && break; [ "$a" = 6 ] && { azwhy; wipe; stop "the temporary sign-in could not get its right"; }; sleep "${PAUSE:-10}"; done
  sec=$(azq ad app credential reset --id "$APP" --display-name temporary --end-date "$(date -u -d '+1 hour' +%Y-%m-%dT%H:%M:%SZ)" --query password -o tsv); [ -n "$sec" ] || { azwhy; wipe; stop "the temporary sign-in got no password"; }
  a=$(printf '%s' "$sec" | python3 -I -c 'import json, sys; print(json.dumps({"service-principal-id": sys.argv[1], "service-principal-secret": sys.stdin.read()}))' "$APP" | win "& $W\\secret.ps1 ([Console]::In.ReadLine())" 2>/dev/null | tr -d '\r\n'); unset sec
  [ "$a" = SAVED ] && pass "sent through SSH to a file that only administrators can read" || { wipe; stop "the temporary sign-in could not be sent to Windows"; }
  hdr "6/6 Connect (up to 10 minutes)"
  send hybrid/arc/connect.ps1 "TENANT=$TENANT" "SUB=$SUB" "GROUP=$AZURE_GROUP" "REGION=$AZURE_REGION" "TAGS=--tags '${AZURE_TAGS// /,}'"; as_system connect.ps1; wipe; cleanup
  # Windows says that it is locked. Does Azure say the same?
  for _ in 1 2 3 4 5 6 7 8; do azq rest --method get --url "$M?$API" -o json | python3 -I "$ROOT/hybrid/arc/proof.py" > "$T/out"; grep -q '^FAIL' "$T/out" || break; sleep "${PAUSE:-30}"; done; ended
  a=$(azq rest --method get --url "$M/extensions?$API" --query 'length(value)' -o tsv); [ "$a" = 0 ] && pass "no extension is installed" || miss "extensions in Azure: ${a:-unknown}";;
remove)
  hdr "1/2 Windows"; run_system hybrid/arc/remove.ps1
  hdr "2/2 Azure"; azq resource delete --ids "$M" >/dev/null
  if [ "$(azq group exists -n "$AZURE_GROUP")" = false ]; then pass "the group does not exist"
  elif [ "$(azq resource list -g "$AZURE_GROUP" --query 'length(@)' -o tsv)" = 0 ]; then azq group delete -n "$AZURE_GROUP" --yes >/dev/null; [ "$(azq group exists -n "$AZURE_GROUP")" = false ] && pass "the server and the group are removed from Azure" || { azwhy; miss "the group is still there"; }
  else miss "the group is not empty, so it stays"; fi;;
*) echo "use: connect or remove"; exit 1;;
esac
verdict
