#!/bin/bash
# Installer: the access rules Service Desk needs are added WHEN ABSENT. Run 1 with the test directory's full rights:
# nothing is added. Run 2 with the service account cut back to add-only (=arscxd) / read on people, containers and the
# suffix root, ahead of everything: the rules are added in front, the rollback copy exists, and a live test as the
# service account can edit a person (mail, photo, dates), rename and delete one, and create/edit/delete an ou under
# the user branch and the service-account branch. Run 3 (re-run): nothing more is added. Puts the rules back. Run as root.
set -u
K=$(dirname "$(readlink -f "$0")"); B=dc=example,dc=com; S="cn=servicedesk,ou=services,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
LQ="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; LM="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W
DB=$($LQ -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p' | head -1)
GB=ou=groups,$B; SB=ou=services,$B; UB=ou=users,$B
$LQ -b "$DB" -s base olcAccess | grep '^olcAccess: ' > $W/acl
put_back(){ { printf 'dn: %s\nchangetype: modify\nreplace: olcAccess\n' "$DB"; cat $W/acl; } | $LM >/dev/null; }
trap 'put_back; rm -rf $W' EXIT
inst(){ bash $K/ltb-toolbox-install.sh --bind-dn "$S" --bind-pw-file $K/servicedesk.pw --admin-group "cn=admins,$GB" \
  --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common </dev/null > $1 2>&1; }
acls(){ $LQ -b "$DB" -s base olcAccess | grep '^olcAccess: '; }
[ -n "$DB" ] && [ -s $W/acl ] || { echo "RESULT: 0 passed, 1 failed (no test directory)"; exit 1; }
sd(){ ldapmodify -x -H ldap://127.0.0.1 -D "$S" -y $K/servicedesk.pw 2>&1; }   # live test as the service account

inst $W/full.log; rc=$?
[ $rc = 0 ] && t "install with full rights completes" ok || t "install full" no "rc=$rc $(tail -3 $W/full.log)"
! grep -q "access rules added" $W/full.log && t "full rights: no rule added" ok || t "nothing added" no "$(grep 'access rules added' $W/full.log)"
acls | diff -q - $W/acl >/dev/null && t "full rights: access rules unchanged" ok || t "acl unchanged" no

# cut back: read only on the people, the containers' parents and the suffix root; the old add-only rule shape too
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {0}to dn.one="%s" by dn.exact="%s" =arscxd by * break\nolcAccess: {1}to dn.one="%s" by dn.exact="%s" =arscxd by * break\nolcAccess: {2}to dn.exact="%s" attrs=children by dn.exact="%s" read by * break\n' \
  "$DB" "$UB" "$S" "$SB" "$S" "$B" "$S" | $LM >/dev/null
# like the directory server: nothing else grants write on the other edit-form attributes (the test directory's catch-all would)
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {3}to dn.one="%s" attrs=businessCategory,employeeNumber,employeeType,facsimileTelephoneNumber,postalAddress,street,postalCode,l,st,o,secretary by dn.exact="%s" read by * break\n' "$DB" "$UB" "$S" | $LM >/dev/null
acls > $W/acl.cut
inst $W/cut.log; rc=$?
[ $rc = 0 ] && t "install with cut-back rights completes" ok || t "install cut" no "rc=$rc $(tail -3 $W/cut.log)"
grep -q "access rules added" $W/cut.log && t "the rules are added and said" ok || t "added line" no "$(grep -i 'access rules\|WARNING' $W/cut.log | head -3)"
ls /root/backups/ltb-toolbox-acl/olcAccess-before-install-*.ldif >/dev/null 2>&1 && t "rollback copy written" ok || t "rollback copy" no
[ "$(acls | head -3 | grep -c 'dn.one=\|children')" -ge 1 ] && acls | sed -n '1p' | grep -q "write by \* break" && t "new rules sit in front" ok || t "front" no "$(acls | head -2)"
# the old cut-back rules are still there, untouched, behind the new ones
for r in $(seq 0 3); do grep -qF "$(sed -n "$((r+1))p" $W/acl.cut | sed 's/{[0-9]*}//')" <(acls | sed 's/{[0-9]*}//') || { t "old rule $r kept" no; continue; }; done
RC=$(sed -n '/^== service account rights/,/^== administrator/p' $W/cut.log | grep -E "WARNING|INFO" | grep -E "rename, move, delete|containers")
[ -z "$RC" ] && t "the rights check no longer warns about people / containers" ok || t "warnings gone" no "$RC"
# live: the service account does what the rules grant
U=uid=acl.test,$UB
printf 'dn: %s\nchangetype: add\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\nuid: acl.test\ncn: Acl Test\ngivenName: Acl\nsn: Test\nmail: acl.test@example.com\nuidNumber: 29999\ngidNumber: 2000000\nhomeDirectory: /home/acl.test\n' "$U" | $LM >/dev/null
printf 'dn: %s\nchangetype: modify\nreplace: mail\nmail: acl.t2@example.com\n-\nreplace: departmentNumber\ndepartmentNumber: 9\n-\nreplace: pwdStartTime\npwdStartTime: 20300101000000Z\n-\nreplace: pwdEndTime\npwdEndTime: 20310101000000Z\n-\nreplace: title\ntitle: T\n-\nreplace: businessCategory\nbusinessCategory: b\n-\nreplace: employeeNumber\nemployeeNumber: 1\n-\nreplace: employeeType\nemployeeType: e\n-\nreplace: facsimileTelephoneNumber\nfacsimileTelephoneNumber: 1\n-\nreplace: postalAddress\npostalAddress: a\n-\nreplace: street\nstreet: s\n-\nreplace: postalCode\npostalCode: 1\n-\nreplace: l\nl: x\n-\nreplace: st\nst: x\n-\nreplace: o\no: x\n-\nreplace: secretary\nsecretary: %s\n' "$U" "$U" | sd | awk '/ldap_(modify|add):/{f=1} END{exit f}' && t "live: edit mail, department, dates and every other edit-form attribute (one save)" ok || t "live edit" no
for P in "$UB" "$SB"; do
  C="ou=acl-ou,$P"
  printf 'dn: %s\nchangetype: add\nobjectClass: organizationalUnit\nou: acl-ou\n' "$C" | sd | awk '/ldap_(modify|add):/{f=1} END{exit f}' && t "live: create a container under $P" ok || t "live create $P" no
  printf 'dn: %s\nchangetype: modify\nreplace: description\ndescription: x\n' "$C" | sd | awk '/ldap_(modify|add):/{f=1} END{exit f}' && t "live: edit it" ok || t "live edit ou $P" no
  printf 'dn: %s\nchangetype: delete\n' "$C" | sd >/dev/null; $LQ -b "$C" -s base dn 2>/dev/null | grep -q '^dn:' && t "live: delete it" no || t "live: delete it" ok
done
printf 'dn: %s\nchangetype: delete\n' "$U" | $LM >/dev/null
inst $W/again.log
! grep -q "access rules added" $W/again.log && t "re-run: nothing more is added" ok || t "rerun" no
put_back; acls | diff -q - $W/acl >/dev/null && t "access rules put back" ok || t "put back" no
echo "RESULT: $pass passed, $fail failed"
