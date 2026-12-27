# windows-platform-lab

Windows Server 2025 with Active Directory, built from code on Proxmox and connected to Azure and Entra ID.
A lab to practise platform work with Windows: every step has a check before, a way back, and a test after.

```mermaid
flowchart LR
  L[Laptop] -->|"SSH, key only"| D
  subgraph proxmox [Proxmox, separate VLAN]
    D["DC01<br/>Windows Server 2025<br/>Active Directory, DNS"]
  end
  D -->|only Microsoft addresses| F{Firewall}
  F --> A["Azure Arc<br/>can see, cannot change"]
  F --> E["Entra ID<br/>25 people, no passwords"]
```

| Part | What it does | Status |
| --- | --- | --- |
| [install](install) | Unattended installation with Secure Boot and TPM. The disk with the password is deleted afterwards | done |
| [domain](domain) | A new forest, folders, groups and 25 made-up people | done |
| [security](security) | Password and lockout policy, only AES for Kerberos, LDAP and SMB signing, 18 kinds of events logged | done |
| [care](care) | Updates and virus definitions by hand, with an alert when something is needed | done |
| [hybrid/arc](hybrid/arc) | Azure Arc with extensions, guest configuration and remote access locked | done |
| [hybrid/sync](hybrid/sync) | Entra Cloud Sync for one folder, without passwords, and sign-in names that Entra accepts | done |

Read more: [decisions](docs/decisions.md), [hybrid identity](docs/hybrid.md), [problems and how I solved them](docs/problems.md).

## What is tested

The scripts do not stop at "installed". They ask the other side, for example:

- A **correct** password without encryption is refused by the directory. A wrong password would prove nothing.
- After RC4 is off and the server has restarted, the administrator can still sign in, with an AES ticket.
  If not, the policy is switched off again by itself.
- Only administrators can create service accounts, in every folder of the domain (BadSuccessor).
- Azure itself says that it cannot install extensions or change settings, not only the agent on the server.
- Entra itself says that 25 people are synced, all from one folder, without an admin role and without passwords.

## Use

    cp lab.conf.example lab.conf          # then fill it in
    scripts/vm.sh install                 # 30 to 60 minutes
    scripts/care.sh update                # Windows updates
    scripts/domain.sh create
    scripts/domain.sh policies
    scripts/arc.sh connect                # needs: az login
    scripts/sync.sh prepare               # then follow docs/hybrid.md
    scripts/sync.sh names
    scripts/sync.sh test

    scripts/vm.sh rollback before_domain  # every change makes a snapshot with a name like this

You need Proxmox VE with 5 GB of free memory, a separate VLAN behind a firewall, and Linux or WSL with `ssh`, `python3`
and the Azure CLI. Windows comes from the evaluation page of Microsoft and works for 180 days.

## How far this is tested

The PowerShell scripts ran on a real server, an Azure trial and a real Entra directory in December 2026. This is a
cleaned copy: addresses became settings, and the scripts in `scripts/` are a shorter version of my own. That shorter
version is tested with stand-ins for Windows, Proxmox and Azure, not yet in one run on a new server.

`scripts/check.sh` runs all checks that need no server, the same as the [pipeline](.github/workflows/ci.yml).

The company and the people do not exist. Security: [SECURITY.md](SECURITY.md). Licence: [MIT](LICENSE).
