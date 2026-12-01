#!/bin/bash
# Directory Tree: Delete next to Edit (person, group, empty container), as alice (admin). Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
X=ou=zztree,ou=groups,$B
cleanup(){ for d in uid=zz.treeperson,ou=users,$B cn=zztreegroup,$X ou=zzinner,$X ou=zzempty,$X $X; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" >/dev/null 2>&1; done
  printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" $B | $M >/dev/null 2>&1; rm -rf $W; }
W=$(mktemp -d); C=$W/c; O=$W/o; trap cleanup EXIT
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
cat <<L | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
dn: $X
objectClass: organizationalUnit
ou: zztree

dn: ou=zzempty,$X
objectClass: organizationalUnit
ou: zzempty

dn: ou=zzinner,$X
objectClass: organizationalUnit
ou: zzinner

dn: cn=zztreegroup,$X
objectClass: groupOfMembers
cn: zztreegroup

dn: uid=zz.treeperson,ou=users,$B
objectClass: inetOrgPerson
uid: zz.treeperson
cn: Zz Treeperson
sn: Treeperson
L
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=directory_tree "$@"; }
post(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=$1" --data-urlencode "dn=$2" --data-urlencode returnto=directorytree; }
gone(){ ! $Q -b "$1" -s base dn 2>/dev/null | grep -q ^dn:; }
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=directorytree"; grep -q 'data-delete="Delete"' $O && t "tree page carries the Delete label" ok || t "delete label" no
ent(){ api --data-urlencode op=entry --data-urlencode "dn=$1" > $O; python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d.get("delete",""),"|",d.get("deletenote",""))' $O; }
r=$(ent "ou=users,$B"); [[ "$r" == "deletecontext | This container is one of"* ]] && t "users branch: Delete shown disabled (main branch)" ok || t "users branch" no "$r"
r=$(ent "$X"); [[ "$r" == "deletecontext | Only an empty container"* ]] && t "non-empty container: Delete disabled (empty it first)" ok || t "non-empty" no "$r"
r=$(ent "ou=zzempty,$X"); [ "$r" = "deletecontext | " ] && t "empty container: Delete offered" ok || t "empty offered" no "$r"
r=$(ent "cn=zztreegroup,$X"); [ "$r" = "deletegroup | " ] && t "group: Delete offered" ok || t "group offered" no "$r"
r=$(ent "uid=zz.treeperson,ou=users,$B"); [ "$r" = "delete | " ] && t "person: Delete offered" ok || t "person offered" no "$r"
api --data-urlencode op=entry --data-urlencode "dn=$X" | grep -qi hassubordinates && t "hasSubordinates hidden" no || t "hasSubordinates not listed as an attribute" ok
u=$(post deletecontext "$X"); ! gone "$X" && [[ "$u" == *"contextresult=contextnotempty"* ]] && t "server refuses a non-empty container" ok || t "server non-empty" no "$u"
u=$(post deletecontext "ou=users,$B"); ! gone "ou=users,$B" && [[ "$u" == *"contextresult=contextprotected"* ]] && t "server refuses the users branch" ok || t "server protected" no "$u"
u=$(post deletecontext "$B"); ! gone "$B" && [[ "$u" == *"contextresult=noentriesfound"* ]] && t "server refuses the directory base" ok || t "server base" no "$u"
u=$(post deletecontext "uid=zz.treeperson,ou=users,$B"); ! gone "uid=zz.treeperson,ou=users,$B" && t "deletecontext refuses a person" ok || t "deletecontext person" no "$u"
u=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=deletecontext&dn=ou=zzempty,$X"); ! gone "ou=zzempty,$X" && t "GET does not delete" ok || t "GET" no "$u"
u=$(post deletecontext "ou=zzempty,$X"); gone "ou=zzempty,$X" && [[ "$u" == *"page=directorytree"*"contextresult=contextdeleteok"* ]] && t "empty container deleted, back to the tree" ok || t "delete empty" no "$u"
u=$(post deletegroup "cn=zztreegroup,$X"); gone "cn=zztreegroup,$X" && [[ "$u" == *"page=directorytree"*"groupresult=groupdeleteok"* ]] && t "group deleted from the tree, back to the tree" ok || t "delete group" no "$u"
u=$(post delete "uid=zz.treeperson,ou=users,$B"); gone "uid=zz.treeperson,ou=users,$B" && [[ "$u" == *"page=directorytree"*"deleteaccountresult=deleteok"* ]] && t "person deleted from the tree, back to the tree" ok || t "delete person" no "$u"
curl -skL $R -c $C -b $C -o $O "$u"; grep -q 'id="tree-result"' $O && grep -q 'alert-success' $O && t "result shown above the tree" ok || t "result banner" no
grep -q "deletecontext" /var/log/service-desk/audit.log 2>/dev/null && t "container delete in the audit log" ok || t "audit" no
echo "RESULT: $pass passed, $fail failed"
