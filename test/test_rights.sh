#!/bin/bash
# Installer: the service account's rights are checked (slapacl, read-only) on an existing directory. Run 1 with
# the test directory's full rights: no WARNING, no INFO. Run 2 with a restricted access rule in front (the service
# account may only READ the disabled-accounts group's members and the group branch's children): both are
# reported as WARNING lines, and the access rules are left exactly as they were. Run 3 with add-only rules
# (=arscxd: add, no delete) on the staff group's members and the user branch's children, and read-only memberUid
# on the disabled-accounts group (a posixGroup): INFO lines for the two add-only features, a WARNING for Disable /
# Enable (memberUid). Puts the rules back. Run as root.
set -u
K=$(dirname "$(readlink -f "$0")"); B=dc=example,dc=com; S="cn=servicedesk,ou=services,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
LQ="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; LM="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W
DB=$($LQ -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p' | head -1)
DG=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $disabled_accounts_group;')
ST=$(sed -n "s/^STAFF_GROUP='\(.*\)'$/\1/p" /etc/ltb-toolbox/toolbox.conf)
GB=ou=groups,$B
$LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' > $W/acl
put_back(){ { printf 'dn: %s\nchangetype: modify\nreplace: olcAccess\n' "$DB"; cat $W/acl; } | $LM >/dev/null; }
trap 'put_back; rm -rf $W' EXIT
inst(){ bash $K/ltb-toolbox-install.sh --bind-dn "$S" --bind-pw-file $K/servicedesk.pw --admin-group "cn=admins,$GB" \
  --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common </dev/null > $1 2>&1; }
rights(){ sed -n '/^== service account rights/,/^== administrator/p' $1; }
[ -n "$DB" ] && [ -s $W/acl ] && [ -n "$DG" ] && [ -n "$ST" ] || { echo "RESULT: 0 passed, 1 failed (no test directory / disabled group)"; exit 1; }

inst $W/full.log; rc=$?
[ $rc = 0 ] && t "install with full rights completes" ok || t "install full" no "rc=$rc $(tail -3 $W/full.log)"
rights $W/full.log | grep -q '^== service account rights' && t "the install report has a rights section" ok || t "rights section" no
! rights $W/full.log | grep -qE 'WARNING|INFO:' && rights $W/full.log | grep -q "has every right the switched-on features need" \
  && t "full rights: no WARNING, no INFO, all rights present" ok || t "full rights" no "$(rights $W/full.log | grep -E 'WARNING|INFO:' | head -3)"

# restricted: read only on the disabled group's members and on the group branch's children (root and everyone
# else fall through to the existing rules)
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {0}to dn.base="%s" attrs=member by dn.exact="%s" read by * break\nolcAccess: {1}to dn.base="%s" attrs=children by dn.exact="%s" read by * break\n' \
  "$DB" "$DG" "$S" "$GB" "$S" | $LM >/dev/null
$LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' > $W/acl.restricted
inst $W/restricted.log; rc=$?
[ $rc = 0 ] && t "install with restricted rights still completes (set -euo pipefail)" ok || t "install restricted" no "rc=$rc $(tail -3 $W/restricted.log)"
R=$(rights $W/restricted.log)
echo "$R" | grep -q "WARNING: $S may not Disable / Enable accounts (the disabled-accounts group) -- missing on $DG: member(write)" \
  && t "missing 'member' write on the disabled group reported" ok || t "disabled group warning" no "$(echo "$R" | grep WARNING | head -3)"
echo "$R" | grep -q "WARNING: $S may not add and delete groups in the group branch -- missing on $GB: children(add)" \
  && t "missing 'children' add on the group branch reported" ok || t "group branch warning" no "$(echo "$R" | grep WARNING | head -3)"
! echo "$R" | grep "WARNING:" | grep -qv "disabled-accounts group\|children(add)" && ! echo "$R" | grep -q "INFO:" && t "nothing else reported" ok || t "only those" no "$(echo "$R" | grep -E 'WARNING:|INFO:' | grep -v 'disabled-accounts group\|children(add)' | head -3)"
echo "$R" | grep -q "2 WARNING(s) above" && t "the count of warnings is said" ok || t "count line" no "$(echo "$R" | tail -1)"
$LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' | diff -q - $W/acl.restricted >/dev/null && t "the check changed no access rule (read-only)" ok || t "acl untouched" no
put_back; $LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' | diff -q - $W/acl >/dev/null && t "access rules put back" ok || t "put back" no

# add only: the staff group's members and the user branch's children =arscxd (add, no delete); the disabled-accounts
# group's memberUid read-only (Disable / Enable keep memberUid in step on a posixGroup)
$LQ -b "$DG" -s base "(objectClass=posixGroup)" dn | grep -q ^dn: && t "the disabled-accounts group is a posixGroup (fixture)" ok || t "fixture posix" no
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {0}to dn.base="%s" attrs=member by dn.exact="%s" =arscxd by * break\nolcAccess: {1}to dn.base="ou=users,%s" attrs=children by dn.exact="%s" =arscxd by * break\nolcAccess: {2}to dn.base="%s" attrs=memberUid by dn.exact="%s" read by * break\n' \
  "$DB" "$ST" "$S" "$B" "$S" "$DG" "$S" | $LM >/dev/null
inst $W/addonly.log; rc=$?
[ $rc = 0 ] && t "install with add-only rights completes" ok || t "install addonly" no "rc=$rc $(tail -3 $W/addonly.log)"
R=$(rights $W/addonly.log)
echo "$R" | grep -q "INFO: $S may change group members (add only: adding members works, removing/changing does not) -- add only on $ST: member$" \
  && t "add-only group members: an INFO line, not a WARNING" ok || t "staff add only" no "$(echo "$R" | grep -E 'WARNING|INFO' | head -4)"
echo "$R" | grep -q "INFO: $S may add people (Create entry) (add only: adding people works, removing/changing does not) -- add only on ou=users,$B: children$" \
  && t "add-only user branch: an INFO line, not a WARNING" ok || t "users add only" no "$(echo "$R" | grep -E 'WARNING|INFO' | head -4)"
echo "$R" | grep -q "WARNING: $S may not Disable / Enable accounts (the disabled-accounts group) -- missing on $DG: memberUid(write)$" \
  && t "read-only memberUid on the disabled group (posixGroup): Disable / Enable WARNING" ok || t "memberUid warning" no "$(echo "$R" | grep WARNING | head -3)"
[ "$(echo "$R" | grep -c 'WARNING:')" = 1 ] && [ "$(echo "$R" | grep -c 'INFO:')" = 2 ] && echo "$R" | grep -q "1 WARNING(s) above" \
  && t "add only: exactly one WARNING and two INFO lines" ok || t "addonly counts" no "$(echo "$R" | grep -E 'WARNING|INFO' | head -5)"
put_back; $LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' | diff -q - $W/acl >/dev/null && t "access rules put back (add only)" ok || t "put back 2" no
[ -n "${SAVE_LOGS:-}" ] && mkdir -p "$SAVE_LOGS" && cp $W/full.log $W/restricted.log $W/addonly.log "$SAVE_LOGS"/   # SAVE_LOGS=DIR keeps the install reports
echo "RESULT: $pass passed, $fail failed"
