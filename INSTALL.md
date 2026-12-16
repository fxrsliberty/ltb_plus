# Installing LDAP ToolBox PLUS on a fresh Ubuntu 24.04 server

These steps build a new OpenLDAP directory and the LDAP Tool Box web applications (Service Desk,
Self Service Password, White Pages) on one server. Everything is served from one HTTPS site behind a
single sign-in.

To add the ToolBox to a server that already runs a directory, skip step 3 and see
[Existing directory](#existing-directory) below.

## 1. What you need

- Ubuntu 24.04 LTS on amd64, freshly installed, with internet access (the LTB packages come from
  `https://ltb-project.org/debian/stable`).
- A root shell (`sudo -i`).
- A DNS name for the server. `hostname -f` must print the name people will use in their browser, or you
  pass `--server-name` in step 4.
- Optional: a TLS certificate and key for that name. Without one, the system's self-signed ("snakeoil")
  certificate is used and browsers show a warning.

## 2. Get the code

```
apt-get update && apt-get install -y git
git clone https://github.com/fxrsliberty/ltb_plus.git /root/ltb_plus
cd /root/ltb_plus
```

Keep this folder. The installer reads its themes, plugins and web pages from it, and you run the
installer from it again for upgrades.

## 3. Create the directory

```
bash ltb-toolbox-newdir.sh --domain example.com --organization "Example Inc"
```

Use your own domain. This script:

- installs OpenLDAP with the base `dc=example,dc=com`
- switches it to the rfc2307bis schema
- loads memberOf, referential integrity and the password policy module
- creates the branches `ou=users`, `ou=groups` and `ou=services`
- creates the service account `cn=servicedesk,ou=services,dc=example,dc=com`, with a random password in
  `/etc/ltb-toolbox/servicedesk.pw` (readable by root only)
- creates an empty admin group, `cn=admins,ou=groups,dc=example,dc=com`

The directory has no administrator password. Root manages it on the server itself (`ldapi:///`).
The script refuses to run if a directory that already holds data is running on the machine.

## 4. Install the ToolBox

```
B=dc=example,dc=com
bash ltb-toolbox-install.sh \
  --bind-dn cn=servicedesk,ou=services,$B \
  --bind-pw-file /etc/ltb-toolbox/servicedesk.pw \
  --admin-group cn=admins,ou=groups,$B \
  --service-desk-fork service-desk \
  --ltb-common ltb-common \
  --first-admin jane.doe
```

The installer asks twice for the first administrator's password (at least 12 characters). It ends
with a `== check` summary and the sign-in address.

Useful options (`bash ltb-toolbox-install.sh --help` lists them all):

| Option | What it does |
|---|---|
| `--server-name NAME` | site name, if `hostname -f` is not the right one |
| `--server-alias "N ..."` | more names the site answers to |
| `--cert FILE --key FILE` | your TLS certificate and key (`--web-chain FILE` for intermediates) |
| `--theme green\|blue` | color theme (`green` is the applications' own look) |
| `--uid-range`, `--gid-range`, `--svc-range MIN-MAX` | number ranges for people, groups and service accounts |
| `--ldaps yes\|no` | directory listens for the network on LDAPS (636) only; default `yes` |

Both plugins in `plugins/` (`linked`, `pci-tools`) are installed with the rest. To leave one out,
delete its folder from your copy before running the installer.

## 5. Sign in

Open `https://<server name>/`. That's the LDAP ToolBox landing page. Sign in as the first
administrator. Administrators also get a Settings page in Service Desk. Self Service Password stays open to
everyone, so people can reset a forgotten password.

The applications live at these addresses on the same site:

| Address | Application |
|---|---|
| `https://<server name>/` | landing page |
| `https://<server name>/servicedesk/` | Service Desk (administrators and operators) |
| `https://<server name>/directory/` | White Pages, the people directory |
| `https://<server name>/password/` | Self Service Password |

The installer prints the same list when it finishes.

If you left out `--first-admin`, the installer offers a one-time setup page instead. You can also run
`ltb-toolbox-admin` as root later.

## 6. What runs afterwards

- `ltb-toolbox-check.timer` (02:30): nightly consistency check. It repairs group memberships and
  reports the rest.
- `ltb-toolbox-backup.timer` (01:45): nightly backup, kept for 14 days in `/var/backups/ltb-toolbox`.
- Settings are stored in `/etc/ltb-toolbox/toolbox.conf`.

## Upgrades

```
cd /root/ltb_plus && git pull
```

Then run the step 4 command again, without `--first-admin`. Re-running is safe: the installer
rewrites only the files it owns, and keeps the number ranges and settings from the first run.

## Existing directory

On a server that already runs OpenLDAP, skip step 3. Give step 4 your own service account
(`--bind-dn`, `--bind-pw-file`) and admin group. Existing groups and the directory's certificate are kept:

- `--staff-group DN`, `--operator-group DN` and `--disabled-group DN` use groups that already exist
  (nothing is created).
- slapd's certificate stays unless you pass `--cert`.
- A directory on the stock `nis` schema is offered an upgrade to rfc2307bis
  (`--upgrade-schema yes|no|ask`). The upgrade is test-loaded first and rolled back if it fails.

Take a backup or a VM snapshot first.
