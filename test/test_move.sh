#!/bin/bash
# Move (Edit container / Edit group): subtree moves, memberships follow, configured branches refused. Root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o
del(){ for d in "$@"; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$d" >/dev/null 2>&1; done; }
cleanup(){ del "ou=zzmv1,ou=groups,$B" "ou=zzmv2,ou=groups,$B" "ou=zzmvp,ou=users,$B" "ou=zzmvq,ou=users,$B"
  printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT; cleanup 2>/dev/null; W=$(mktemp -d); C=$W/c; O=$W/o
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
cat <<L | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
dn: ou=zzmv1,ou=groups,$B
objectClass: organizationalUnit
ou: zzmv1

dn: ou=zzmv2,ou=groups,$B
objectClass: organizationalUnit
ou: zzmv2

dn: ou=zzmvp,ou=users,$B
objectClass: organizationalUnit
ou: zzmvp

dn: ou=zzmvq,ou=users,$B
objectClass: organizationalUnit
ou: zzmvq

dn: uid=zz.mover,ou=zzmvp,ou=users,$B
objectClass: inetOrgPerson
uid: zz.mover
cn: Zz Mover
sn: Mover

dn: cn=zzmvg,ou=zzmv1,ou=groups,$B
objectClass: groupOfMembers
cn: zzmvg
member: uid=alice,ou=users,$B
member: uid=zz.mover,ou=zzmvp,ou=users,$B
L
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
tok(){ grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/'; }
mv_(){ # page dn to
  g "page=$1&dn=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$2")"
  curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=$1" --data-urlencode "action=$1" --data-urlencode "dn=$2" --data-urlencode "token=$(tok)" --data-urlencode "description=moved by test" --data-urlencode "move_to=$3"; }
g "page=updategroup&dn=cn%3Dzzmvg%2Cou%3Dzzmv1%2Cou%3Dgroups%2Cdc%3Dexample%2Cdc%3Dcom"
grep -q 'name="move_to"' $O && grep -q "value=\"ou=zzmv2,ou=groups,$B\"" $O && t "Edit group offers a Location choice" ok || t "group location choice" no
mv_ updategroup "cn=zzmvg,ou=zzmv1,ou=groups,$B" "ou=zzmv2,ou=groups,$B"
grep -q "Group moved" $O && $Q -b "cn=zzmvg,ou=zzmv2,ou=groups,$B" -s base dn | grep -q ^dn: && t "group moved to zzmv2" ok || t "group move" no
$Q -b "uid=alice,ou=users,$B" -s base memberOf | grep -qi "cn=zzmvg,ou=zzmv2" && t "alice's memberOf follows the group" ok || t "memberOf follows" no
g "page=updatecontext&dn=ou%3Dzzmvp%2Cou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"
python3 - $O "ou=zzmvp,ou=users,$B" <<'PY2' && t "Edit container offers locations, never itself" ok || t "container choice" no
import re,sys
p=open(sys.argv[1]).read(); m=re.search(r'<select[^>]*name="move_to".*?</select>', p, re.S)
assert m and ('value="%s"' % sys.argv[2]) not in m.group(0) and m.group(0).count("<option") >= 2
PY2
mv_ updatecontext "ou=zzmvp,ou=users,$B" "ou=zzmvq,ou=users,$B"
$Q -b "uid=zz.mover,ou=zzmvp,ou=zzmvq,ou=users,$B" -s base dn | grep -q ^dn: && t "people container moved with the person inside" ok || t "container move" no
$Q -b "cn=zzmvg,ou=zzmv2,ou=groups,$B" -s base member | grep -qi "uid=zz.mover,ou=zzmvp,ou=zzmvq" && t "group member value rewritten to the new place" ok || t "member rewritten" no "$($Q -b "cn=zzmvg,ou=zzmv2,ou=groups,$B" -s base member | tr '\n' ' ')"
grep -q "Container moved" $O && t "result: Container moved" ok || t "moved message" no
mv_ updatecontext "ou=zzmvq,ou=users,$B" "ou=zzmvp,ou=zzmvq,ou=users,$B"
$Q -b "ou=zzmvq,ou=users,$B" -s base dn | grep -q ^dn: && grep -q "not offered" $O && t "moving into its own sub-container refused" ok || t "into self" no
g "page=updatecontext&dn=ou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"
! grep -q 'name="move_to"' $O && grep -q "Named in Service Desk" $O && t "users branch: no Move, reason shown" ok || t "users protected page" no
mv_ updatecontext "ou=users,$B" "$B"
$Q -b "ou=users,$B" -s base dn | grep -q ^dn: && t "users branch move refused by the server" ok || t "users protected server" no
g "page=updategroup&dn=cn%3Dadmins%2Cou%3Dgroups%2Cdc%3Dexample%2Cdc%3Dcom"
! grep -q 'name="move_to"' $O && t "admin group: no Move" ok || t "admin group protected" no
mv_ updatecontext "ou=zzmv1,ou=groups,$B" "$B"
$Q -b "ou=zzmv1,$B" -s base businessCategory | grep -q "businessCategory: groups" && t "container moved to the top keeps its kind (groups)" ok || t "top kind" no
del "ou=zzmv1,$B"
tail -n 20 /var/log/service-desk/audit.log | grep -q '"movegroup","result":"groupmoved"' && tail -n 20 /var/log/service-desk/audit.log | grep -q '"movecontext","result":"contextmoved"' && t "moves in the audit log" ok || t "audit" no
echo "RESULT: $pass passed, $fail failed"
