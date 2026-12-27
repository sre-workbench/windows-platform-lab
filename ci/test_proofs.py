"""The proofs decide if a claim is true, so they are tested with good and bad answers."""
import json, pathlib, subprocess, sys, tempfile, unittest
ROOT = pathlib.Path(__file__).resolve().parent.parent

def arc(answer):
    return subprocess.run([sys.executable, "-I", ROOT / "hybrid/arc/proof.py"], input=answer, capture_output=True, text=True).stdout

def sync(users, passwords=None, admins=()):
    with tempfile.TemporaryDirectory() as d:
        for name, value in (("u", users), ("o", [{"onPremisesLastPasswordSyncDateTime": passwords}]), ("r", [{"members": [{"id": x} for x in admins]}])):
            pathlib.Path(d, name).write_text(json.dumps({"value": value}))
        return subprocess.run([sys.executable, "-I", ROOT / "hybrid/sync/proof.py", d], capture_output=True, text=True).stdout

def people(n=25, unit="Staff"):
    return [{"id": str(i), "userPrincipalName": "p%d@demo.onmicrosoft.com" % i, "onPremisesSyncEnabled": True,
             "onPremisesSamAccountName": "p%d" % i, "onPremisesDistinguishedName": "CN=p%d,OU=%s,DC=ad" % (i, unit)} for i in range(n)]

class Arc(unittest.TestCase):
    def answer(self, **c):
        c = {"extensionsEnabled": "false", "guestConfigurationEnabled": "false", "incomingConnectionsPorts": [], **c}
        return arc(json.dumps({"properties": {"status": "Connected", "agentConfiguration": c}}))
    def test_locked(self): self.assertNotIn("FAIL", self.answer())
    def test_extensions_open(self): self.assertIn("FAIL", self.answer(extensionsEnabled="true"))
    def test_remote_access_open(self): self.assertIn("FAIL", self.answer(incomingConnectionsPorts=["22"]))
    def test_no_answer(self): self.assertIn("FAIL", arc("not json"))

class Sync(unittest.TestCase):
    def test_good(self): self.assertNotIn("FAIL", sync(people()))
    def test_one_missing(self): self.assertIn("FAIL 24 people", sync(people(24)))
    def test_wrong_folder(self): self.assertIn("FAIL", sync(people(unit="Admins")))
    def test_admin_role(self): self.assertIn("FAIL", sync(people(), admins=["3"]))
    def test_passwords(self): self.assertIn("FAIL", sync(people(), passwords="2026-01-01T00:00:00Z"))

if __name__ == "__main__": unittest.main()
