#!/bin/bash
# Create entry: type (person / group) and contexts (Service Desk fork), as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  for d in "cn=zz-in-sub,ou=zz-sub,ou=groups,$B" "ou=zz-sub,ou=groups,$B" "ou=zz-forged,ou=services,$B" "uid=quinn.test,ou=users,$B" "uid=quinn.forged,ou=services,$B" "cn=zz-ctx-test,ou=groups,$B" "cn=zz-ctx-forged,ou=services,$B"; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done; rm -rf $W; }
trap cleanup EXIT
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
g "page=create"; grep -q 'page=creategroup' $O && grep -q 'Context' $O && t "Create entry: type selector and Context" ok || t "type/context on create" no
grep -q '<option value="ou=users,dc=example,dc=com" selected>users</option>' $O && t "person context: users (selected)" ok || t "person contexts" no "$(grep -o '<option value="ou=[^"]*"[^>]*>[^<]*' $O | tr '\n' ';')"
miss=""; g "page=creategroup"; for c in "groups"; do grep -q ">$c</option>" $O || miss="$miss $c"; done
miss=${miss:-}; [ -z "$miss" ] && t "group contexts include groups" ok || t "group contexts" no "missing:$miss"
mkp(){ curl -sk $R -c $C -b $C -o $O -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=create" --data-urlencode action=createentry --data-urlencode "create_branch=$1" --data-urlencode firstname0=Quinn --data-urlencode "lastname0=$2" --data-urlencode "identifier0=$3" --data-urlencode "mail0=$3@example.com"; }
mkp "ou=users,$B" Test quinn.test >/dev/null; $Q -b ou=users,$B "(uid=quinn.test)" dn | grep -q ^dn: || $Q -b ou=users,$B "(sn=Test)" dn | grep -q "^dn: uid=quinn" && t "person created in people" ok || t "person create" no
e=$($Q -b ou=users,$B "(sn=Test)" objectClass uidNumber gidNumber homeDirectory loginShell uid)
echo "$e" | grep -q "objectClass: posixAccount" && echo "$e" | grep -qE "uidNumber: 1[0-9]{6}" && echo "$e" | grep -q "gidNumber: $($Q -b cn=staff,ou=groups,$B -s base gidNumber | sed -n 's/^gidNumber: //p')" && echo "$e" | grep -q "homeDirectory: /home/" && echo "$e" | grep -q "loginShell: /bin/bash" && t "new person has a Linux login (uid number, primary group staff, home, shell)" ok || t "posix login" no "$(echo $e)"
[ "$($Q -b ou=users,$B "(&(objectClass=inetOrgPerson)(!(objectClass=posixAccount)))" dn | grep -c ^dn:)" = 0 ] && t "every person has a Linux login" ok || t "people without Linux login" no
$Q -b "cn=staff,ou=groups,$B" -s base member memberUid | grep -qi "member: uid=quinn" && t "new person joined staff (everyone)" ok || t "staff default group" no "$($Q -b cn=staff,ou=groups,$B -s base member | tail -2)"
# deleting the account takes its username out of Linux groups too
qd=$($Q -b ou=users,$B "(sn=Test)" dn uid | sed -n 's/^dn: //p' | head -1); qu=$($Q -b "$qd" -s base uid | sed -n 's/^uid: //p')
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=delete" --data-urlencode "dn=$qd" >/dev/null
! $Q -b "$qd" -s base dn 2>/dev/null | grep -q ^dn: && [ "$($Q -b $B "(memberUid=$qu)" dn | grep -c ^dn:)" = 0 ] && t "deleted account leaves no memberUid behind" ok || t "memberUid after delete" no "$qu in $($Q -b $B "(memberUid=$qu)" dn | grep -c ^dn:) group(s)"
mkp "ou=services,$B" Forged quinn.forged >/dev/null; $Q -b ou=services,$B "(sn=Forged)" dn | grep -q ^dn: && t "forged person context" no || t "forged person context refused" ok
mkg(){ curl -sk $R -c $C -b $C -o $O -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=creategroup" --data-urlencode action=creategroup --data-urlencode "name=$1" --data-urlencode "branch=$2" --data-urlencode "firstmember=uid=carol,ou=users,$B"; }
r=$(mkg zz-ctx-test "ou=groups,$B"); $Q -b "cn=zz-ctx-test,ou=groups,$B" -s base dn 2>/dev/null | grep -q ^dn: && t "group created in groups" ok || t "group create in context" no "$r"
r=$(mkg zz-ctx-forged "ou=services,$B"); $Q -b ou=services,$B "(cn=zz-ctx-forged)" dn | grep -q ^dn: && t "forged group context" no || t "forged group context refused" ok
# containers
g "page=createcontext"; grep -q 'name="parent"' $O && t "Container type offered" ok || t "container page" no
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=createcontext" --data-urlencode action=createcontext --data-urlencode name=zz-sub --data-urlencode "description=test container" --data-urlencode "parent=ou=groups,$B")
$Q -b "ou=zz-sub,ou=groups,$B" -s base objectClass | grep -q organizationalUnit && t "container groups › zz-sub created" ok || t "container create" no "$r"
g "page=creategroup"; grep -q ">groups › zz-sub</option>" $O && t "empty sub-container offered for groups at once" ok || t "sub-container context" no
r=$(mkg zz-in-sub "ou=zz-sub,ou=groups,$B"); $Q -b "cn=zz-in-sub,ou=zz-sub,ou=groups,$B" -s base dn 2>/dev/null | grep -q ^dn: && t "group created inside groups › zz-sub" ok || t "group in sub" no "$r"
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=createcontext" --data-urlencode action=createcontext --data-urlencode name=zz-forged --data-urlencode "parent=ou=services,$B")
$Q -b ou=services,$B "(ou=zz-forged)" dn | grep -q ^dn: && t "forged container parent" no || t "forged container parent refused" ok
echo "RESULT: $pass passed, $fail failed"
