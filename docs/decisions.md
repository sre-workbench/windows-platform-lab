# Decisions

| Decision | Why |
| --- | --- |
| A VLAN of its own, closed to the internet | A domain controller has no reason to browse. Only the Microsoft addresses for Arc and sync are open. For updates the firewall opens by hand, and the script does not end quietly while it is still open |
| SSH with a key, no remote desktop | Everything is a script, so nobody needs a desktop. The one step that needs a window goes through an SSH tunnel and closes by itself after an hour |
| A snapshot before every change | A domain controller is hard to repair and easy to roll back. This is safe here because there is only one: with two or more, do not go back to a snapshot without reading about it first |
| Policies in new policy objects | The two default policies of Windows stay as they are, so going back means switching off one link |
| Long passwords without a forced change | 14 characters, the last 24 not again, locked for 10 minutes after 10 wrong tries |
| RC4 off, but only after proof | The script first looks for accounts without AES keys, then signs in with AES, and only then keeps the policy |
| No automatic updates | The server restarts when I decide. In return, [windows-watch](../care/windows-watch.sh) compares the installed build with the list of Microsoft every day and sends a message |
| Arc can only look | The agent is locked before it connects, so there is no moment in which Azure could change the server |
| Sync without passwords | Nobody signs in to the cloud with these accounts, so their password hashes have no reason to leave the server. For real users this choice is different: password hash sync also gives a way to sign in when the domain is down |
| A gMSA for the sync agent | Windows manages its password, nobody knows it, and it only has AES keys |

Scripts that write policies or work for the sync agent run as SYSTEM. An SSH key proves who you are to the server, but not to the domain. The
alternative is typing the domain password for every step. [as-system.ps1](../scripts/as-system.ps1) starts one script as
a task, shows its output and removes the task.
