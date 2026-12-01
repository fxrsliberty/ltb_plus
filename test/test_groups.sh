#!/bin/bash
# Group list and group pages for every kind of group (Service Desk fork), as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  printf 'dn: cn=printers,ou=groups,%s\nchangetype: modify\ndelete: memberUid\nmemberUid: bob\n' $B | $M >/dev/null 2>&1
  printf 'dn: cn=printers,ou=groups,%s\nchangetype: modify\ndelete: member\nmember: uid=bob,ou=users,%s\n' $B $B | $M >/dev/null 2>&1
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=zz-empty-group,ou=groups,$B" 2>/dev/null
  printf 'dn: cn=release-managers,ou=groups,ou=engineering,ou=departments,%s\nchangetype: modify\ndelete: uniqueMember\nuniqueMember: uid=erin,ou=users,%s\n' $B $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=welcome"
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode "apiendpoint=$1" "${@:2}"; }
api search-api --data-urlencode action=searchallgroups --data-urlencode draw=1 --data-urlencode start=0 --data-urlencode length=100 > $O
n=$(python3 -c "import json;print(json.load(open('$O'))['recordsTotal'])"); total=$($Q -b $B "(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames)(objectClass=groupOfMembers)(objectClass=posixGroup))" dn | grep -c ^dn:)
[ "$n" = "$total" ] && t "list shows every kind of group ($n)" ok || t "group count" no "$n vs $total"
python3 - $O <<'PY' && t "location column: printers in groups" ok || t "location" no
import json,sys
rows=json.load(open(sys.argv[1]))['data']
r=[x for x in rows if x[0].startswith('cn=printers,')][0]
assert ['groups'] in r[1:], r
PY
page(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=display&dn=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$1")"; }
page "cn=printers,ou=groups,$B"; grep -q "Grace Green" $O && t "printers page lists grace" ok || t "printers members" no
grep -q "groups<br>" $O && t "group page shows the location" ok || t "page location" no
r=$(api update_group_membership --data-urlencode "userdn=uid=bob,ou=users,$B" --data-urlencode "dn=cn=printers,ou=groups,$B" --data-urlencode checked=true)
$Q -b "cn=printers,ou=groups,$B" -s base member memberUid | grep -q "memberUid: bob" && $Q -b "cn=printers,ou=groups,$B" -s base member | grep -qi "member: uid=bob" && t "add bob to printers -> member + memberUid" ok || t "posix add" no "$r"
r=$(api update_group_membership --data-urlencode "userdn=uid=bob,ou=users,$B" --data-urlencode "dn=cn=printers,ou=groups,$B" --data-urlencode checked=false)
$Q -b "cn=printers,ou=groups,$B" -s base memberUid | grep -q "memberUid: bob" && t "remove bob from printers" no "$r" || t "remove bob from printers" ok
# AD-compatible groups only, no placeholder entry
[ "$($Q -b $B "(&(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames))(!(objectClass=groupOfMembers)))" dn | grep -c ^dn:)" = 0 ] && t "no groupOfNames / groupOfUniqueNames groups" ok || t "non-compliant groups left" no
$Q -b "cn=nobody,$B" -s base dn 2>/dev/null | grep -q ^dn: && t "no nobody entry" no || t "no nobody entry" ok
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=creategroup" --data-urlencode action=creategroup --data-urlencode name=zz-empty-group --data-urlencode "branch=ou=groups,$B")
e=$($Q -b "cn=zz-empty-group,ou=groups,$B" -s base objectClass member gidNumber)
echo "$e" | grep -q "objectClass: groupOfMembers" && echo "$e" | grep -q "objectClass: posixGroup" && echo "$e" | grep -q gidNumber && ! echo "$e" | grep -q "member:" && t "new group: groupOfMembers + posixGroup, number, no members, no placeholder" ok || t "new group shape" no "$(echo $e)"
r=$(api update_group_membership --data-urlencode "userdn=uid=heidi,ou=users,$B" --data-urlencode "dn=cn=zz-empty-group,ou=groups,$B" --data-urlencode checked=true)
e=$($Q -b "cn=zz-empty-group,ou=groups,$B" -s base member memberUid); echo "$e" | grep -qi "member: uid=heidi" && echo "$e" | grep -q "memberUid: heidi" && t "add heidi: member + memberUid in step" ok || t "member+memberUid" no "$r"
$Q -b "uid=heidi,ou=users,$B" -s base memberOf | grep -qi "memberOf: cn=zz-empty-group" && t "memberOf covers groupOfMembers" ok || t "memberOf groupOfMembers" no
r=$(api update_group_membership --data-urlencode "userdn=uid=heidi,ou=users,$B" --data-urlencode "dn=cn=zz-empty-group,ou=groups,$B" --data-urlencode checked=false)
e=$($Q -b "cn=zz-empty-group,ou=groups,$B" -s base member memberUid); ! echo "$e" | grep -qE "member:|memberUid:" && t "remove last member: group empty, no placeholder" ok || t "empty after remove" no "$r $(echo $e)"
ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=zz-empty-group,ou=groups,$B" 2>/dev/null
echo "RESULT: $pass passed, $fail failed"
