# LDAP ToolBox PLUS suite

Installation on a fresh Ubuntu 24.04 server: see [INSTALL.md](INSTALL.md).

Generic, site-neutral additions to the LDAP Tool Box web applications, meant to be offered upstream
(ltb-project) as updates or as a complete fork:

1. Installer: builds an "LDAP ToolBox" landing page with Apache form login (single sign-on for the
   apps) in upstream's default look; upgrades a stock (nis) directory to rfc2307bis.
2. Add Group, with a generic context picker (branches found from the directory itself).
3. List of all groups: every group object, with its location from the root of the tree.
4. Directory: tree browser and editor.

Site rules (numbering ranges, protected groups, synchronisations) are not part of this project; they
plug in through hooks.

test/fixture.sh builds a sample directory (dc=example,dc=com, stock schema) on a test machine.

Layout: accounts live in `ou=users` (`ou=people` is still found on directories that only have that),
groups in `ou=groups`, service accounts in `ou=services`.

An existing directory keeps its own groups and certificate: `ltb-toolbox-install.sh --staff-group DN
--operator-group DN --disabled-group DN` uses groups that are already there (nothing is created; disabled
accounts are never added to the everyone group), and slapd's certificate stays unless `--cert` is given.
Any other web site that answers to the same server name is switched off (a2ensite brings it back).

Themes: `--theme NAME` (a folder under `themes/` holding a `theme.css`) or `--theme DIR` colors every
page; without it the applications keep their own look (`green`). Themes: `green`, `blue` (navy).

Plugins: optional parts live in `plugins/<name>/` (the installer runs each one's `install.sh` after Service
Desk; `uninstall.sh` takes it away again when a later kit no longer has it) and, for Service Desk, in the
fork's `plugins/<name>/plugin.php` (pages, Settings switches and links, account-page cards, events after
group changes, Disable and Enable). A plugin's install.sh declares its own installer options with a
`# option: --name ...` line. Hooks for plugins: `/usr/local/lib/ltb-toolbox/hooks/admin-added.d/` (run after
the first administrator is made, by `ltb-toolbox-admin` and the setup page), `admin-removed.d/` (before
`ltb-toolbox-admin remove` deletes a temporary administrator) and `check-skip-branches.d/`
(branches a plugin manages: the nightly check leaves their accounts' permanent locks alone and does not count
their numbers against the counters; duplicate numbers are still reported).

Passwords: on a directory on this machine, new passwords are stored as ARGON2 hashes (slapd's argon2 module);
existing hashes keep working and are replaced as people change their passwords.

## Layout of this repository

- `/` -- the LDAP ToolBox installer, its tools, web pages, themes, tests and plugins (`plugins/`: `linked`
  accounts, `pci-tools`).
- `service-desk/` -- the extended Service Desk (a fork of https://github.com/ltb-project/service-desk, branch `toolbox`).
- `ltb-common/` -- the extended LTB common library (a fork of https://github.com/ltb-project/ltb-common, branch `toolbox`).

## License

Same licensing as the parent project, LDAP Tool Box (https://github.com/ltb-project): the GNU General
Public License, version 3 (see `LICENSE`). Code taken from LTB keeps its original headers (GPL version 2
or, at your option, any later version).
