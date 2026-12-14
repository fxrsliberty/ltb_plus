#!/bin/bash
# Roles: bob in operators (not admins) vs alice (admins). Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; F=/var/lib/service-desk/settings.json; OP="cn=operators,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $1 $B "$(slappasswd -s "$2")" | $M >/dev/null; }
PA=$(gen); PB=$(gen); setpw alice "$PA"; setpw bob "$PB"
printf 'dn: %s\nchangetype: modify\nadd: member\nmember: uid=bob,ou=users,%s\n' $OP $B | $M >/dev/null 2>&1
W=$(mktemp -d); cp -p $F $W/settings.save 2>/dev/null || touch $W/settings.none
cleanup(){ for u in alice bob; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done
  printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=bob,ou=users,%s\n' $OP $B | $M >/dev/null 2>&1
  if [ -f $W/settings.none ]; then rm -f $F; else cp -p $W/settings.save $F; chown www-data:www-data $F; fi; rm -rf $W; }
trap cleanup EXIT
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
g(){ curl -skL $R -c $1 -b $1 -o $W/o "https://$H/servicedesk/index.php?$2"; }
$Q -b "$OP" -s base objectClass | grep -q groupOfMembers && t "operators group exists (groupOfMembers)" ok || t "operators group" no
login $W/a alice "$PA"; login $W/b bob "$PB"
g $W/b "page=welcome"; grep -q 'page=create"' $W/o && grep -q 'page=searchall"' $W/o && ! grep -qE 'page=(settings|directorytree)' $W/o && t "default: bob (operator) has the day-to-day features, not Settings or the Directory Tree" ok || t "bob default menu" no "$(grep -oE 'page=[a-z]+' $W/o | sort -u | tr '\n' ' ')"
g $W/b "page=settings"; grep -q 'role="switch"' $W/o && t "bob refused Settings page" no || t "bob refused Settings page" ok
g $W/a "page=welcome"; grep -q 'page=settings' $W/o && t "alice (admin) sees Settings" ok || t "alice settings" no
g $W/a "page=settings"; TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $W/o | sed -E 's/.*value="([0-9a-f]+)"/\1/')
grep -q '<option value="admin" selected>Admins only</option>' $W/o && grep -q '<option value="all" selected>Admins and operators</option>' $W/o && t "Settings: defaults mix Admins only and Admins and operators" ok || t "defaults on page" no
ARGS=(--data-urlencode "token=$TOKEN" --data-urlencode "r[use_rename]=all" --data-urlencode "r[use_directorytree]=all"); for k in $(grep -oE 'name="s\[[a-z_]+\]" value="1" checked' $W/o | sed -E 's/name="s\[([a-z_]+)\].*/\1/'); do ARGS+=(--data-urlencode "s[$k]=1"); done
for c in $(grep -oE 'name="c\[[a-z_]+\]"' $W/o | sed -E 's/name="c\[([a-z_]+)\]"/\1/'); do v=$(python3 - $W/o $c <<'PY2'
import re,sys
p=open(sys.argv[1]).read(); m=re.search(r'name="c\[%s\]"[^>]*>(.*?)</select>' % sys.argv[2], p, re.S)
s=re.search(r'<option value="([^"]*)"[^>]*selected', m.group(1)) if m else None
print(s.group(1) if s else "")
PY2
); ARGS+=(--data-urlencode "c[$c]=$v"); done
curl -sk $R -c $W/a -b $W/a -o /dev/null "https://$H/servicedesk/index.php?page=settings" "${ARGS[@]}"
python3 -c "import json;r=json.load(open('$F'))['_roles'];assert r['use_rename']=='all' and r['use_directorytree']=='all'" 2>/dev/null && t "admin opens Rename and Directory Tree to operators" ok || t "role saved" no "$(cat $F)"
rm -f $W/b; login $W/b bob "$PB"
g $W/b "page=welcome"; grep -q 'page=directorytree' $W/o && t "bob now has the Directory Tree" ok || t "bob granted" no "$(grep -oE 'page=[a-z]+' $W/o | sort -u | tr '\n' ' ')"
g $W/b "page=settings"; grep -q 'role="switch"' $W/o && t "bob still has no Settings" no || t "bob still has no Settings" ok
g $W/a "page=welcome"; grep -q 'page=create"' $W/o && t "alice keeps Create entry" ok || t "alice create" no
# t317: Lock account follows its role on the server too (the page and the POST), not only in the menu
CU="uid=carol,ou=users,$B"; locked(){ $Q -b "$CU" -s base pwdAccountLockedTime | grep -q pwdAccountLockedTime; }
unlockc(){ printf 'dn: %s\nchangetype: modify\ndelete: pwdAccountLockedTime\n' "$CU" | $M >/dev/null 2>&1; }
python3 - $F <<'PY3'
import json,sys
d=json.load(open(sys.argv[1])); d.setdefault("_roles",{})["use_lockaccount"]="admin"; json.dump(d,open(sys.argv[1],"w"))
PY3
chown www-data:www-data $F; rm -f $W/b; login $W/b bob "$PB"; unlockc
post(){ curl -sk $R -c $1 -b $1 -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=lockaccount" --data-urlencode "dn=$CU"; }
g $W/b "page=welcome"; grep -q 'page=create"' $W/o && t "bob is signed in" ok || t "bob signed in" no "$(grep -oE 'page=[a-z]+|<title>[^<]*' $W/o | sort -u | tr '\n' ' ')"
post $W/b >/dev/null; locked && t "Lock admins only: bob's POST still locked carol" no || t "Lock admins only: bob's POST refused on the server" ok
post $W/a >/dev/null; locked && t "Lock admins only: alice can lock carol" ok || t "alice lock" no; unlockc
python3 - $F <<'PY3'
import json,sys
d=json.load(open(sys.argv[1])); d["_roles"]["use_lockaccount"]="all"; json.dump(d,open(sys.argv[1],"w"))
PY3
chown www-data:www-data $F
u=$(post $W/b); locked && t "Lock opened to operators: bob can lock carol" ok || t "bob lock when allowed" no "$u $(cat $F)"; unlockc
# t393: the administrators group itself is changed by administrators only, on the server (the API), whatever the role settings say
AG=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $admin_group;')
python3 - $F <<'PY3'
import json,sys
d=json.load(open(sys.argv[1])); d["_roles"]["use_groupmembership"]="all"; json.dump(d,open(sys.argv[1],"w"))
PY3
chown www-data:www-data $F; rm -f $W/b; login $W/b bob "$PB"; g $W/b "page=welcome"
ismem(){ $Q -b "$AG" -s base member | grep -qi "^member: $CU\$"; }
gm(){ curl -sk $R -c $1 -b $1 -o $W/o "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=update_group_membership --data-urlencode "userdn=$CU" --data-urlencode "dn=$AG" --data-urlencode "checked=$2"; }
gm $W/b true; ismem && t "admins group: bob (operator) added carol despite use_groupmembership=all" no || t "admins group: bob's add refused on the server" ok
gm $W/b true; grep -q '"error":"actionforbidden"' $W/o && t "admins group: refusal is actionforbidden" ok || t "refusal text" no "$(head -c 200 $W/o)"
gm $W/a true; ismem && t "admins group: alice (admin) can add carol" ok || t "alice add to admins group" no "$(head -c 200 $W/o)"
gm $W/b false; ismem && t "admins group: bob cannot remove carol" ok || t "bob removed carol from the admins group" no
gm $W/a false; ismem && t "admins group: alice remove" no || t "admins group: alice can remove carol" ok
echo "RESULT: $pass passed, $fail failed"
