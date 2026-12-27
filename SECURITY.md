# Security

This is a lab, not a product. Only the newest version on `main` is maintained.

**Found a problem?** Please use *Security > Report a vulnerability* on this repository, not a public issue.

What to expect in the code:

- No passwords, keys, Azure IDs or real addresses. Passwords go through the input of SSH, never on a command line.
- One exception: Windows Setup needs the first password in its answer file. That file is on a disk that only root can
  read, and it is deleted when the installation ends, also after an error.
- The product key in `install/autounattend.xml` is a public key for the evaluation edition.

Known limits:

- One domain controller. A real domain needs at least two.
- Administration happens with the built-in Administrator over SSH. A real domain needs separate, personal admin accounts.
- The clock follows a public time server, because there is no time source inside the lab.
