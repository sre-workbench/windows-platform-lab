# Hybrid identity

## Azure Arc

`scripts/arc.sh connect` does this in a fixed order:

1. Install the agent. Its signature must be from Microsoft.
2. Lock it: no extensions, no guest configuration, no incoming connections.
3. Make a temporary sign-in: it can only add servers, only in one resource group, and works for one hour.
4. Connect, and delete the temporary sign-in in Azure and on the server, also after an error.
5. Ask Azure what it sees. The locks must be on there too.

`scripts/arc.sh remove` takes everything away again.

## Entra Cloud Sync

`scripts/sync.sh prepare` first blocks **soft match** and **hard match**. Without this, an account in the local domain
can take over a cloud account with the same name. Then it installs the agent, not signed in.

The sign-in needs a person with MFA:

1. `scripts/sync.sh open`, and start the tunnel that it shows. Connect remote desktop to `127.0.0.1:33890`.
2. The sign-in window starts by itself. Use an account that lives in the directory, with the role Hybrid Identity
   Administrator. An account from outside has no password there, so I made a temporary one and deleted it afterwards.
   Is the page white? Then an address is closed in the firewall: open the web for these few minutes.
3. Choose *Create gMSA*. The account is already there, with only AES keys. The program asks for the domain administrator:
   write the short domain name in front, like `SILVERPARCEL\administrator`. Confirm and exit.
4. `scripts/sync.sh close`.
5. Entra admin center, *Entra Connect > Cloud sync > New configuration*: turn password hash sync off, set the scope to
   the folder `Staff`, set the limit for accidental deletes to 5. Try one person with *Provision on demand*, then enable.

`scripts/sync.sh test` asks Entra for the result.

## Sign-in names

A domain that ends in `.internal` cannot be verified, so Entra replaces the ending of every sign-in name with the first
name of the directory. `scripts/sync.sh names` does what a real migration does too: it adds a name that Entra knows as an
extra UPN suffix, gives it to the people in one folder only, and waits until Entra follows. The account names in the
domain stay the same.

Before that, it checks three things in Entra: is the name known, does Entra follow changed names
(`synchronizeUpnForManagedUsersEnabled`), and is the number of people right.
