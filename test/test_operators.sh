#!/bin/bash
# Operators group: one group, installer value primary, Settings choice changes it at once. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; SF=/var/lib/service-desk/settings.json
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }; PA=$(gen); PC=$(gen)
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $1 $B "$(slappasswd -s "$2")" | $M >/dev/null; }
W=$(mktemp -d); cp -p $SF $W/s.keep 2>/dev/null || touch $W/s.none
cleanup(){ for u in alice carol; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=zzops,ou=groups,$B" >/dev/null 2>&1
  if [ -f $W/s.none ]; then rm -f $SF; else cp -p $W/s.keep $SF; fi; rm -rf $W; }
trap cleanup EXIT
setpw alice "$PA"; setpw carol "$PC"
OPS=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $operators_group;')
[ -n "$OPS" ] && $Q -b "$OPS" -s base description | grep -q "^description: " && t "installer wrote the operators group with a description" ok || t "operators group config" no "$OPS"
printf 'dn: cn=zzops,ou=groups,%s\nobjectClass: groupOfMembers\ncn: zzops\nmember: uid=carol,ou=users,%s\n' $B $B | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
g(){ curl -skL $R -c $1 -b $1 -o $W/o "https://$H/servicedesk/index.php?$2"; }
login $W/c carol "$PC"; g $W/c "page=welcome"; grep -q "only for its administrators and operators" $W/o && t "carol (in zzops only) refused" ok || t "carol refused first" no
login $W/a alice "$PA"; g $W/a "page=settings"
grep -q 'name="c\[operators_group\]"' $W/o && grep -q "value=\"cn=zzops,ou=groups,$B\"" $W/o && t "Settings lists groups for the operators choice" ok || t "settings choice" no
TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $W/o | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
ARGS=(--data-urlencode "token=$TOKEN" --data-urlencode "c[operators_group]=cn=zzops,ou=groups,$B")
for k in $(grep -oE 'name="s\[[a-z_]+\]" value="1" checked' $W/o | sed -E 's/name="s\[([a-z_]+)\].*/\1/'); do ARGS+=(--data-urlencode "s[$k]=1"); done
for c in create_identifier_format theme; do v=$(python3 - $W/o $c <<'PY'
import re,sys
p=open(sys.argv[1]).read(); m=re.search(r'name="c\[%s\]"[^>]*>(.*?)</select>' % sys.argv[2], p, re.S)
s=re.search(r'<option value="([^"]*)"[^>]*selected', m.group(1)) if m else None
print(s.group(1) if s else "")
PY
); ARGS+=(--data-urlencode "c[$c]=$v"); done
curl -sk $R -c $W/a -b $W/a -o /dev/null "https://$H/servicedesk/index.php?page=settings" "${ARGS[@]}"
grep -q "\"operators_group\": \"cn=zzops,ou=groups,$B\"" $SF && t "choice saved" ok || t "saved" no "$(tr -d '\n' < $SF | head -c 300)"
$Q -b "cn=zzops,ou=groups,$B" -s base description | grep -q "^description: operators$" && t "new operators group got the description 'operators'" ok || t "description" no
rm -f $W/c; login $W/c carol "$PC"; g $W/c "page=welcome"; ! grep -q "only for its administrators and operators" $W/o && grep -qi 'logout' $W/o && t "carol now signs in as operator" ok || t "carol operator" no
g $W/a "page=updategroup&dn=cn%3Dzzops%2Cou%3Dgroups%2Cdc%3Dexample%2Cdc%3Dcom"; ! grep -q 'name="move_to"' $W/o && t "the operators group cannot be moved" ok || t "move protect" no
echo "RESULT: $pass passed, $fail failed"
