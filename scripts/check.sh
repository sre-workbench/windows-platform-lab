#!/usr/bin/env bash
# All checks that need no server. The pipeline runs the same file.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
bad=0; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ok() { printf '\e[1;32mPASS\e[0m %s\n' "$1"; }; no() { printf '\e[1;31mFAIL\e[0m %s\n' "$1"; bad=1; }
shellcheck -x -S warning -e SC2015 scripts/*.sh install/pve.sh care/windows-watch.sh && ok "ShellCheck" || no "ShellCheck"
# The Windows scripts hold places like @ADDRESS@. They are filled with examples first, then PowerShell itself reads them
while read -r f; do
  mkdir -p "$T/$(dirname "$f")"
  sed -E 's/@(NOW|PREFIX|MINBUILD)@/24/g; s/@TAGS@/--tags env=lab/g; s/@(ADDRESS|GATEWAY|CLOSED|HASH|TENANT|SUB|GROUP|REGION|NEW)@/example/g' "$f" > "$T/$f"
done < <(find . -name '*.ps1')
grep -rnE '@[A-Z]+@' "$T" && no "a place in a script is not known" || ok "every place in the Windows scripts has a value"
if CHECK=$T pwsh -NoProfile -File ci/lint.ps1; then ok "PowerShell and PSScriptAnalyzer"; else no "PowerShell or PSScriptAnalyzer"; fi
python3 -c 'import xml.dom.minidom as x; x.parse("install/autounattend.xml")' && ok "the answer file is valid XML" || no "the answer file is not valid XML"
python3 -B -m unittest discover -q -s ci 2>&1 && ok "tests of the two proofs" || no "tests of the two proofs"
# Only example and loopback addresses, no IDs, no passwords
if git grep -nIE '(^|[^0-9.])([0-9]{1,3}\.){3}[0-9]{1,3}' -- ':!install/pve.sh' | grep -vE '192\.0\.2\.|127\.0\.0\.1|0\.0\.0\.0|1\.2\.840\.113556'; then no "an address that is not an example"; else ok "only example addresses"; fi
if git grep -nIiE '[A-Za-z0-9._-]+\.onmicrosoft\.com' | grep -v 'demo\.onmicrosoft\.com'; then no "the name of a real directory"; else ok "no name of a real directory"; fi
exit $bad
