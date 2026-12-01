#!/bin/bash
# Department groups and departmentNumber in step (Service Desk fork), as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; D="ou=departments,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  for a in member memberUid; do v=uid=heidi,ou=users,$B; [ $a = memberUid ] && v=heidi; printf 'dn: cn=sales,%s\nchangetype: modify\ndelete: %s\n%s: %s\n' "$D" $a $a "$v" | $M >/dev/null 2>&1; done
  printf 'dn: uid=heidi,ou=users,%s\nchangetype: modify\ndelete: departmentNumber\n' $B | $M >/dev/null 2>&1
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=zz-dept,$D" 2>/dev/null; rm -rf $W; }
trap cleanup EXIT
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=welcome"
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode "apiendpoint=$1" "${@:2}"; }
dep(){ $Q -b "uid=$1,ou=users,$B" -s base departmentNumber | sed -n 's/^departmentNumber: //p' | tr '\n' ' '; }
[ "$(dep carol)" = "engineering " ] && [ "$(dep erin)" = "sales " ] && t "carol: engineering, erin: sales (from their groups)" ok || t "initial departments" no "carol '$(dep carol)' erin '$(dep erin)'"
api update_group_membership --data-urlencode "userdn=uid=heidi,ou=users,$B" --data-urlencode "dn=cn=sales,$D" --data-urlencode checked=true >/dev/null
[ "$(dep heidi)" = "sales " ] && t "heidi joins sales -> departmentNumber sales" ok || t "join" no "'$(dep heidi)'"
api update_group_membership --data-urlencode "userdn=uid=heidi,ou=users,$B" --data-urlencode "dn=cn=sales,$D" --data-urlencode checked=false >/dev/null
[ -z "$(dep heidi)" ] && t "heidi leaves sales -> cleared" ok || t "leave" no "'$(dep heidi)'"
api update_group_membership --data-urlencode "userdn=uid=heidi,ou=users,$B" --data-urlencode "dn=cn=staff,ou=groups,$B" --data-urlencode checked=true >/dev/null
[ -z "$(dep heidi)" ] && t "non-department group leaves the department alone" ok || t "non-dept" no "'$(dep heidi)'"
api search-api --data-urlencode action=display --data-urlencode "targetDN=uid=carol,ou=users,$B" --data-urlencode draw=1 --data-urlencode start=0 --data-urlencode length=1 > $O
grep -q '"engineering"' $O && t "account page data shows Department: engineering" ok || t "SD display" no
curl -skL $R -c $C -b $C -o $O "https://$H/directory/index.php?page=display&dn=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("uid=carol,ou=users,dc=example,dc=com"))')"
grep -q "Department" $O && grep -q "engineering" $O && t "White Pages shows Department: engineering" ok || t "WP display" no
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=creategroup" --data-urlencode action=creategroup --data-urlencode name=zz-dept --data-urlencode "branch=$D" --data-urlencode "firstmember=uid=grace,ou=users,$B"
[ "$(dep grace)" = "zz-dept " ] || api update_group_membership --data-urlencode "userdn=uid=grace,ou=users,$B" --data-urlencode "dn=cn=zz-dept,$D" --data-urlencode checked=true >/dev/null
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=deletegroup" --data-urlencode "dn=cn=zz-dept,$D")
! $Q -b "cn=zz-dept,$D" -s base dn 2>/dev/null | grep -q ^dn: && [ -z "$(dep grace)" ] && t "deleting a department group clears it from its members" ok || t "delete clears" no "'$(dep grace)' $r"
echo "RESULT: $pass passed, $fail failed"
