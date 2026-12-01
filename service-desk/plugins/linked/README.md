# Linked accounts (Service Desk plugin)

Every active member of a source group gets a second account `<login><suffix>` (e.g. `jane.doe.adm`)
with its own password, kept in a mirror group. Zones are added and removed by administrators on
**Settings > Linked accounts**; the default place is next to the source group (`ou=<group>` beside
`cn=<group>`, mirror group `cn=<group><suffix>` in that container). Removing a zone closes its accounts
(permanent lock, out of the mirror group); nothing is deleted.

- Account page: the person sees their accounts, sets each one's password (must differ from the main one);
  whoever may Unlock clears a twin's failed-password lock (`$use_linkedunlock`, a Settings switch).
- In step at once after a source group change, Disable and Enable; nightly by `ltb-toolbox-linked sync`
  (the LDAP ToolBox kit's `plugins/linked`, which also installs the engine, timer and sudo rule).
- Create does not offer the zones' branches: twins are made by the sync only.
- Existing accounts: twins are found by their `uid` attribute (any RDN); new twins use the RDN the branch's
  twins or the directory's people use (`rdn` kept with the zone). An existing twin's RDN, uid, numbers and home
  never change; with RDN cn, cn stays the login and only sn / givenName / displayName follow. Adding a zone on a
  branch that already holds its accounts shows what it would change and waits for "Adopt".
- Numbers: twin = person's uidNumber + the zone's offset; refused when the twins' range (people's actual numbers
  in `$linked_people_bases` / the people branch, with the people block) lands in the people block, on people's
  numbers, in the service-account block or on another zone's; a twin whose number is taken or in the block is
  not made (reported, system log tag ltb-toolbox-linked). The people counter is never moved.
- Changes: the page never writes the directory; it calls the engine (`/usr/local/sbin/ltb-toolbox-linked`, root)
  through its sudo rule and shows the report. A zone is recorded only when every write worked. Each changing
  form asks for the signed-in person's own password (the account card: their current password), passed to the
  engine for that request only, which checks it by binding as them.
- Adding a zone: the group and the place must be chosen (no defaults); a place typed with "Next to the group"
  chosen is refused. An adoption preview that would lock existing accounts leads with a red WARNING.
- Zone list: `$linked_zones_file` (default: `linked-zones.json` next to the Settings file).

Files: `plugin.php` (registration), `lib.php`, `linkedaccount.php`, `linkedzones.php`, `templates/`, `lang/`.
Dropping the folder removes the feature; Service Desk itself does not depend on it.
