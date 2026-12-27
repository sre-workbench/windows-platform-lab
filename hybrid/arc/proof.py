# What does Azure itself say about the connected server? stdin: the answer of Azure
import json, sys
try: p = json.load(sys.stdin)["properties"]
except Exception: print("FAIL Azure does not know this server"); print("END"); raise SystemExit
c = p.get("agentConfiguration") or {}
def t(ok, a, b): print(("PASS " + a) if ok else ("FAIL " + b))
off = lambda v: str(v).lower() == "false"
t(p.get("status") == "Connected", "Azure sees the server as connected", "Azure sees the server as: %s" % p.get("status"))
t(off(c.get("extensionsEnabled")), "Azure confirms: no extensions can be installed", "Azure says that extensions are: %s" % c.get("extensionsEnabled"))
t(off(c.get("guestConfigurationEnabled")), "Azure confirms: it cannot change settings in Windows", "Azure says that changing settings is: %s" % c.get("guestConfigurationEnabled"))
t(not c.get("incomingConnectionsPorts"), "Azure confirms: no remote access", "Azure says that remote access is open")
print("INFO agent version %s, %s" % (str(p.get("agentVersion", "?")).replace(".", "-"), p.get("osSku", "?")))
print("END")
