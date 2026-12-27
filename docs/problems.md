# Problems and how I solved them

**The new domain was not in DNS.** The promotion ended well, but the DNS zones were missing, and making them by hand
failed too.

- My first idea was the SSH login, because a login with a key has no proof of identity for the domain. So I ran the same
  commands as SYSTEM. They still failed: the idea was wrong, but now there was an error code, 123, "invalid name".
- So I made two small test zones with different endings. The one with `.internal` worked, the one with `.example` did not.
- `.example` is reserved for documentation, which is why I had chosen it, and the DNS server of Windows refuses it. A
  domain cannot simply be renamed, so I went back to the snapshot and made it again as `.internal`. Windows then made the
  zones by itself.

What I kept from it: the domain test looks up its own SRV record, and the script refuses `.example` before it starts.

**Switching RC4 off would have locked out the administrator.** Its password was older than the domain, so the account had
no AES key. The script now looks for such accounts first, sets a new password, and signs in with Kerberos to read the
encryption type of the ticket from the event log.

**A test that proved too little.** To see if the directory refuses passwords without encryption, my first test used an
account that does not exist. A login like that fails anyway. The second test used a real account, but .NET answered with
an error that I did not expect, and the test gave no clear result. The [test now](../security/ldap-test.ps1) makes a
temporary account, sends its correct password without encryption, and reads the answer byte by byte. Code 8 means that the
directory wants a stronger way.

**The Microsoft page for the sync sign-in stayed white.** Two causes at once: the enhanced security of the old browser in
Windows Server was still on for this user, and one address of the sign-in page was closed in the firewall. I opened the
web for the sign-in, closed it again, and checked from inside Windows that it was closed.

**Two accounts that did not work in the sync sign-in.** My own Azure account comes from outside the directory and has no
password there, so I used a temporary account with only the needed role and deleted it afterwards. And the domain
administrator was "not found" until I wrote the short domain name in front of it.

**The first sync configuration failed with "[object Object]".** The log in Entra showed that the first start
of the sync service was rolled back. The second try worked, so I do not know the deeper cause.

**The synced people got strange names.** See [sign-in names](hybrid.md#sign-in-names).

**A check that was too strict.** My test said that the sync account was in a group. That group was Performance Log Users,
which gives no control over the domain. The test now accepts that group and names every other one.
