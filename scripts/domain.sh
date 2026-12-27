#!/usr/bin/env bash
# The domain.   domain.sh create | test | policies | aesoff
# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"
adminkey() { send security/adminkey.ps1; printf '%s\n' "$PW" | win "& $W\\adminkey.ps1 ([Console]::In.ReadLine()) $1" 2>/dev/null | tr -d '\r' | hide > "$T/out"; wipe; ended; grep -q '^LOGIN' "$T/out" && ! grep -q '^FAIL' "$T/out"; }
case "${1:-}" in
create)
  hdr "1/5 Check: nothing is changed yet"
  case "$DOMAIN" in *.example) stop "the DNS server of Windows refuses names that end in .example, see docs/problems.md";; esac
  awake
  send domain/promote.ps1; send domain/structure.ps1; send domain/precheck.ps1; as_admin precheck.ps1
  [ "$bad" = 0 ] || { wipe; stop "nothing was changed"; }
  if ! grep -q '^DC ' "$T/out"; then
    hdr "2/5 Snapshot"; pve snapshot before_domain || { wipe; stop "no snapshot, so no domain"; }
    hdr "3/5 Make the domain (10 to 20 minutes)"; password "The repair password of the domain (DSRM), not the one of Administrator"
    # The password goes through the input of SSH, so it is never on a command line or in a file
    printf '%s\n' "$PW" | win "& $W\\promote.ps1 ([Console]::In.ReadLine()) $DOMAIN $SHORT" 2>/dev/null | tr -d '\r' | hide > "$T/out"; unset PW; ended
    grep -q '^PASS the domain is made' "$T/out" || { wipe; stop "the domain was not made. To go back: scripts/vm.sh rollback before_domain"; }
    restart || stop "to go back: scripts/vm.sh rollback before_domain"
  fi
  hdr "4/5 Fill the domain"
  send domain/structure.ps1; as_admin structure.ps1 "$COMPANY"; wipe
  run_system domain/clock.ps1
  hdr "5/5 The test"; run_admin domain/test.ps1;;
test) awake; member; hdr "The domain: the test"; run_admin domain/test.ps1;;
policies)
  awake; member
  hdr "1/5 Is the domain healthy?"; run_admin domain/test.ps1; [ "$bad" = 0 ] || stop "the domain is not healthy, so nothing was changed"
  hdr "2/5 Snapshot"; pve snapshot before_policies || stop "no snapshot, so nothing was changed"
  hdr "3/5 A new password for Administrator, because the old one has no AES key"; password "A new password for Administrator"
  adminkey set || { unset PW; stop "the new password was not proven, so no policy was made"; }
  hdr "4/5 The policies, and a restart"; run_system security/policies.ps1; restart && domain_awake
  # The proof that matters: can the administrator still sign in with only modern encryption?
  adminkey test || { info "the sign-in failed, so the policy for only AES is switched off again"; run_system security/aesoff.ps1; adminkey test; }
  unset PW; run_system security/ldap-test.ps1
  hdr "5/5 The test"; run_admin domain/test.ps1
  [ "$bad" = 0 ] || info "to go back: scripts/vm.sh rollback before_policies";;
aesoff) awake; member; hdr "Allow older encryption again"; run_system security/aesoff.ps1;;
*) echo "use: create, test, policies or aesoff"; exit 1;;
esac
verdict
