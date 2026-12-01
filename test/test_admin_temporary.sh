#!/bin/bash
# ltb-toolbox-admin --temporary / remove: a throwaway administrator for browser checks on a directory whose people's
# passwords are unknown. Created while administrators exist, marked temporary, one-time password shown once (here
# captured into a root-only file, never printed), signs in to Service Desk; with the linked accounts plugin its
# twins are made; "remove" takes it out of every group, deletes its twins and the entry; refused for anyone not
# marked temporary. Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; AG="cn=admins,ou=groups,$B"; N=zz.rehearsal
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; A=/usr/local/sbin/ltb-toolbox-admin; E=/usr/local/sbin/ltb-toolbox-linked
W=$(mktemp -d); chmod 700 $W; C=$W/c; K=$(dirname "$(readlink -f "$0")")
cleanup(){ $A remove $N >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
[ -x $E ] && [ -f $K/linked_zones.json ] && $E import $K/linked_zones.json >/dev/null 2>&1

$A --temporary --name $N > $W/out 2>&1; r=$?
sed -n 's/^    //p' $W/out | tail -1 | tr -d '\n' > $W/pw
DN=$($Q -b "ou=users,$B" "(uid=$N)" dn | sed -n 's/^dn: //p')
[ $r = 0 ] && [ -n "$DN" ] && [ "$(wc -c < $W/pw)" -ge 20 ] && grep -q "One-time password for $N" $W/out && t "temporary administrator made while administrators exist, one-time password shown once (captured unseen)" ok || t "create" no "rc=$r $(grep -v '^    ' $W/out | tail -3)"
$Q -b "$DN" -s base description | grep -q 'description: temporary LDAP ToolBox administrator' && $Q -b "$AG" -s base member | grep -qi "member: $DN" && t "marked temporary, member of the administrators" ok || t "marked" no
ldapwhoami -x -H ldap://127.0.0.1 -D "$DN" -y $W/pw >/dev/null 2>&1 && t "signs in with the one-time password" ok || t "bind" no
printf 'httpd_username=%s&httpd_password=%s' $N "$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(open(sys.argv[1]).read()),end="")' $W/pw)" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $W/page "https://$H/servicedesk/index.php?page=settings"
grep -q 'name="token"' $W/page && t "Service Desk: the Settings page opens (administrator)" ok || t "service desk" no
$A --temporary --name $N >/dev/null 2>&1; [ $? = 1 ] && t "the same name again is refused" ok || t "again" no
if [ -x $E ]; then
  $Q -b $B "(uid=$N.adm)" dn | grep -q ^dn: && $Q -b $B "(uid=$N.vpn)" dn | grep -q ^dn: && t "its linked accounts were made" ok || t "twins made" no
fi
$A remove alice >/dev/null 2>&1; r=$?; [ $r = 1 ] && $Q -b "uid=alice,ou=users,$B" -s base dn | grep -q ^dn: && t "remove refuses someone not marked temporary (alice kept)" ok || t "refuse" no "$r"
$A remove $N > $W/rm 2>&1; r=$?
[ $r = 0 ] && ! $Q -b "ou=users,$B" "(uid=$N)" dn | grep -q ^dn: && ! $Q -b $B "(|(member=$DN)(memberUid=$N))" dn | grep -q ^dn: && grep -q "deleted $DN" $W/rm && t "remove: out of every group, entry deleted" ok || t "remove" no "rc=$r $(tail -3 $W/rm)"
if [ -x $E ]; then
  ! $Q -b $B "(uid=$N.*)" dn | grep -q ^dn: && ! $Q -b $B "(memberUid=$N.*)" dn | grep -q ^dn: && t "its linked accounts deleted and out of their groups" ok || t "twins gone" no "$($Q -b $B "(uid=$N.*)" dn)"
fi
! /usr/local/sbin/ltb-toolbox-check 2>&1 | grep -q "$N" && t "nightly check: nothing left about it" ok || t "check" no
$A remove $N >/dev/null 2>&1; [ $? = 1 ] && t "removing it again: not found" ok || t "remove again" no
echo "RESULT: $pass passed, $fail failed"
