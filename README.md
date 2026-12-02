# LDAP ToolBox PLUS suite

## Aim

[LDAP Tool Box](https://ltb-project.org) (LTB) provides solid, separate web applications for an LDAP
directory: Service Desk, Self Service Password and White Pages. LTB PLUS takes that framework as it is
and builds it into one complete directory-management suite for OpenLDAP. It keeps upstream's code,
look and licence, and adds what a team needs to run a directory day to day without other tools:

- **One install, one sign-in.** A single installer sets up the three applications on one HTTPS site, with
  a landing page and one Apache form sign-in shared by all of them. It can also build a new, empty
  directory for you.
- **Groups and structure, not just people.** Create, edit, move and delete groups and containers (OUs)
  from Service Desk. A full **List of all groups** and a **Directory Tree** browser/editor cover the whole
  directory.
- **Linux-ready accounts.** New people get a POSIX login (uidNumber from a protected range, primary group,
  home directory). Numbers are never given out twice, and Linux group membership (memberUid) is kept in
  step with the directory's groups.
- **A modern schema.** Stock `nis` directories are upgraded to rfc2307bis (groups usable both as LDAP and
  POSIX groups), with a test load first and automatic rollback if it fails.
- **Roles.** Administrators and operators, with per-feature access set on a **Settings** page in Service
  Desk.
- **Housekeeping built in.** Password policy with ARGON2 hashes, departments, a disabled-accounts group,
  the audit log switched on, a nightly consistency check that repairs memberships, and nightly backups with a restore
  tool.
- **Room to grow.** A plugin system and hooks let each site add its own rules (numbering, protected
  groups, synchronisations) without changing the core. Two plugins are included: **linked accounts**
  (a second, separate account for each member of a group, e.g. `jane.doe.adm`) and **pci-tools**
  (service-account review, password rotation and directory snapshots).

Everything here is meant to be offered back to the LTB project, as updates or as a complete fork.

## Install

See [INSTALL.md](INSTALL.md): a fresh Ubuntu 24.04 server, from clone to first sign-in.

## Layout of this repository

- `/`: the installer (`ltb-toolbox-install.sh`), the new-directory and schema scripts, the
  admin/check/backup/restore tools, web pages, themes, plugins (`plugins/linked`, `plugins/pci-tools`)
  and tests (`test/`).
- `service-desk/`: the extended Service Desk (a fork of https://github.com/ltb-project/service-desk,
  branch `toolbox`).
- `ltb-common/`: the extended LTB common library (a fork of https://github.com/ltb-project/ltb-common,
  branch `toolbox`).

## For developers

- **Plugins** live in `plugins/<name>/`. The installer runs each one's `install.sh` after Service Desk, and
  `uninstall.sh` removes it again when a later kit no longer includes it. On the Service Desk side, a
  plugin adds `plugins/<name>/plugin.php` in the fork: pages, Settings switches and links, account-page
  cards, and events after group changes, Disable and Enable. A plugin declares its own installer options
  with a `# option: --name ...` line in its `install.sh`.
- **Hooks** are in `/usr/local/lib/ltb-toolbox/hooks/`:
  - `admin-added.d/`: runs after the first administrator is created.
  - `admin-removed.d/`: runs before a temporary administrator is deleted.
  - `check-skip-branches.d/`: names branches a plugin manages. The nightly check leaves their accounts'
    locks alone and doesn't count their numbers against the counters.
- **Extra web server rules**: the installer rewrites its Apache site on every run, so local additions
  (for example a reverse proxy to another application on the same server) go in their own files in
  `/etc/ltb-toolbox/apache.d/*.conf`. The HTTPS site includes them, and they survive upgrades.
- **Themes**: `--theme NAME`, where NAME is a folder under `themes/` holding a `theme.css`. Included:
  `green` (upstream's look) and `blue`.
- **Test data**: `test/fixture.sh` builds a sample directory (`dc=example,dc=com`, stock schema) on a
  test machine.

## License

Same licence as the parent project, LDAP Tool Box (https://github.com/ltb-project): the GNU General
Public License, version 3 (see `LICENSE`). Code taken from LTB keeps its original headers (GPL version 2
or, at your option, any later version).
