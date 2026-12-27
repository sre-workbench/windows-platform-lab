# Read only: the synced people as Entra sees them. Argument: a folder with the answers u (users), o (organization) and r (roles). Prints no names.
import json, sys
d = sys.argv[1]
try:
    u, o, r = [json.load(open(d + "/" + f))["value"] for f in "uor"]
except Exception:
    print("FAIL Entra could not be read"); print("END"); raise SystemExit
def t(ok, a, b): print(("PASS " + a) if ok else ("FAIL " + b))
s = [x for x in u if x.get("onPremisesSyncEnabled")]
if not s: print("INFO nobody is synced yet, %d account in Entra" % len(u)); print("END"); raise SystemExit
t(len(s) == 25, "25 people are synced", "%d people are synced, expected 25" % len(s))
t(all(",ou=staff," in (x.get("onPremisesDistinguishedName") or "").lower() for x in s), "all of them come from Staff", "someone comes from another place than Staff")
t(not any((x.get("onPremisesSamAccountName") or "").lower() in ("administrator", "krbtgt", "guest") for x in s), "no administrator of the domain is synced", "an administrator of the domain is synced")
t(all(x["userPrincipalName"].endswith(".onmicrosoft.com") for x in s), "all sign-in names end in .onmicrosoft.com", "a sign-in name has another ending")
t(not any(x.get("onPremisesProvisioningErrors") for x in s), "no sync errors", "there are sync errors")
ids = {x["id"] for x in s}
t(not any(m["id"] in ids for z in r for m in z.get("members", [])), "nobody of them has an admin role in Entra", "someone of them has an admin role in Entra")
t(not (o[0] or {}).get("onPremisesLastPasswordSyncDateTime"), "no passwords were sent to Microsoft", "passwords are synced too")
print("INFO accounts that live only in Entra: %d" % (len(u) - len(s)))
print("END")
