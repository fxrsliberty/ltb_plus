# pci-tools (LDAP ToolBox plugin, optional)

PCI DSS tools for directory servers, installed by `ltb-toolbox-install.sh`
on every run (plugins step). They were hand-installed on the directory server / the staging server / the second directory server before (Claude_work
ltb_service_desk kit); this plugin replaces those copies in place, same names.

| Tool | What |
|---|---|
| `ltb-svcaccount-review [--max-age DAYS]` | service accounts: owner, purpose, created, password age, last use; flags NO-OWNER, OWNER-GONE, NO-PURPOSE, NO-PASSWORD, OLD-PASSWORD, LOGIN-CAPABLE, UNUSED; exit 1 when something is flagged (PCI 7.2.5.1 / 8.6.3) |
| `ltb-svcpasswd NAME` | new 32-character password for a service account (by cn or uid), shown once on the terminal, logged without the value (PCI 8.6.2 / 8.6.3) |
| `ltb-ldap-snapshot "why"` / `log [n]` / `diff [A [B]]` | git snapshots of cn=config and the directory in `/root/backups/ldap-git` (root only, never pushed; an existing repository is kept) |
| last-bind tracking | `olcLastBind TRUE`, `olcLastBindPrecision 3600` on the directory's database: `pwdLastSuccess` = last use, at most hourly (PCI 8.2.6) |

What they read (site-neutral): `/etc/ltb-toolbox/toolbox.conf` -- `BASE` (the directory), `BIND_DN` (its branch
holds the service accounts), `DISABLED_GROUP` (an owner in it is "gone"). Other service-account branches:
`SERVICE_BASES='dn;dn'` in `/etc/ltb-toolbox/pci-tools.conf`.

Changes from the hand-installed versions: no separate contexts file (service branches read from
toolbox.conf); OWNER-GONE = owner missing or in the disabled-accounts group (was: gidNumber 2008); a service
account is found by cn or uid (was: cn, lower case); the review skips containers; snapshot data is
`slapcat -b BASE` (was `-n 1`); a new password always has every character class. No timers (there were none).
Removing the plugin (a kit without it) takes the tools away; the snapshot repository and last-bind tracking
stay. Test: `test/test_pci_tools.sh` (root, test machine).
