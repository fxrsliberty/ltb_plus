# Linked accounts (LDAP ToolBox plugin)

Every active member of a source group gets a second account `<login><suffix>` (e.g. `jane.doe.adm`)
with its own password, in a mirror group. Administrators add and remove zones on Service Desk's
**Settings > Linked accounts** (the Service Desk side lives in the fork's `plugins/linked/`).

This folder holds the server side, installed by `ltb-toolbox-install.sh` (plugins step):

- Every change is made by the engine as root over the local socket (a directory may give Service Desk's own
  account only read access to a zone's branch, as INT does for ou=DMZ). The page runs the engine through one sudo
  rule -- `same`, `sync [ZONE]`, `add [--adopt]` (zone JSON on stdin), `remove ZONE`, `setpw ZONE TWIN` (password
  on stdin), `unlock ZONE TWIN`; nothing else -- and shows its report. A zone is recorded only when every write
  worked; otherwise it is rolled back and the page says so.
- Who is asking (q562): through the web server's sudo rule every request carries credentials on stdin (NUL
  between fields, never arguments, never logged) and the engine checks them by binding as that person:
  `add`/`remove`/`sync` -- an administrator's login and password (`add`: then the zone JSON); `unlock` -- an
  administrator, or an operator when Unlock is open to operators; `setpw` -- the twin's own person's current
  main password, then the new twin password. Without credentials (after a group change, Disable, Enable) the web
  server's `sync` only closes twins; making and reopening wait for an administrator's "Bring in step now" or the
  nightly run. Root itself (timer, ltb-toolbox-admin) is trusted; the setup page passes the new administrator's
  own credentials to the hook. Refusals go to the system log (tag ltb-toolbox-linked).
- Twin passwords are set as root, which slapd's password policy does not check, so the engine applies the
  effective policy itself: pwdMinLength (at least 12), ppm's settings from pwdCheckModuleArg (classes, minimum
  quality, RDN and attribute values, forbidden characters, consecutive characters) and the cracklib dictionary
  ppm uses; never the person's main password.
- `ltb-toolbox-linked` -> /usr/local/sbin: `sync` (nightly timer, 02:40), `list`, `branches`,
  `import FILE`, `remove NAME`, `remove-all`, `same DN` (the "must differ from the main password" check,
  the only thing the web server may run as root, via one sudo rule).
- Hooks: `admin-added.d/linked` (a new administrator gets their accounts at once), `check-skip-branches.d/linked`
  (the nightly check leaves the twins' locks alone and does not count their numbers against the counters,
  removed zones' too; duplicate numbers are still reported).
- Scripted adoption (q564): a zone in `--linked-accounts FILE` with `"adopt": true` adopts the accounts already in
  its branch -- `import` prints the preview, then applies it, and refuses the zone when it would lock more than
  half of them unless `"lock_ok": true`. `preview FILE|-` (root, read-only) shows the same without changing
  anything and needs only this engine and Service Desk's plugins/linked/lib.php (a dry run uses it from the kit).
- Installer option `--linked-accounts FILE|none`: add the zones of a JSON list (scripted rebuilds; zones already
  there are kept) or remove every zone. Example: `test/linked_zones.json`. A zone list kept by older installers
  in `/etc/ltb-toolbox/linked.json` moves to Service Desk's zone list on the first run.
- `uninstall.sh`: run by a later kit without this plugin (engine, timer, sudo rule, hooks removed; the
  directory is not touched).

Numbers: a twin gets its person's uidNumber + the zone's offset -- never a number from the people counter,
and the counter is never moved for it. A zone's offset is checked against the numbers it would give: the
people's actual numbers (the people branch, or `$linked_people_bases`) together with the people block
(`$create_uidnumber_min`/`_max`), + offset, must stay out of the people block, the numbers people hold, the
service-account block (`$create_service_uidnumber_min`/`_max`) and every other zone's twins. The page suggests
the smallest round offset that fits: people 10001-19999 -> 10000; ENT-like (old numbers from 3001, block
1000000-1999999, service accounts 3000000+) -> 4000000. At creation a twin whose number is inside the people
block or already used by any entry is not made: the sync reports `FAILED: no linked account for ...` (exit 1),
the system log gets it (tag `ltb-toolbox-linked`), and the person has no twin until the number is fixed.

Existing accounts: twins are found by their `uid` attribute in the zone's branch, whatever their RDN; new twins
get the RDN the branch's twins (or the directory's people) use -- `cn=<login>.dmz` on a cn-named directory,
`uid=...` otherwise (kept with the zone as `rdn`). An existing twin's RDN, uid, uidNumber, gidNumber and home
are never changed; when the RDN is cn, cn stays the login and only sn / givenName (displayName if it has one)
follow the person. Adding a zone onto a branch that already holds its accounts (adoption) changes nothing
until confirmed: the page shows what would change and asks; `import` needs `"adopt": true` in the zone.

Removing a zone closes its accounts (permanent lock, out of the mirror group); nothing is deleted. Adding it again shows
what it would do to those closed accounts (an adoption) and, once confirmed, opens them. Tests: `test/test_linked.sh`, `test/test_linked_zones.sh` (run as root on a test machine).
