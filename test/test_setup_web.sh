#!/bin/bash
# First-time setup web page (/sso/login_new.html + setup.php) with the one-time code. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; AG="cn=admins,ou=groups,$B"; ST=/var/lib/ltb-toolbox/setup.json
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W; PW="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
saved=$($Q -b "$AG" -s base member | sed -n 's/^member: //p')
inst(){ bash /root/ltb-test/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file /root/ltb-test/servicedesk.pw --admin-group $AG --service-desk-fork /root/ltb-test/sd-fork --ltb-common /root/ltb-test/ltb-common 2>&1 < /dev/null | tail -4; }
# removed as ltb-toolbox-admin remove does: plugins' admin-removed hooks first (their accounts go along)
cleanup(){ for h in /usr/local/lib/ltb-toolbox/hooks/admin-removed.d/*; do [ -x "$h" ] && "$h" "uid=zz.web,ou=users,$B" >/dev/null 2>&1; done
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "uid=zz.web,ou=users,$B" 2>/dev/null
  for g in "$AG" "cn=staff,ou=groups,$B"; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=zz.web,ou=users,%s\n' "$g" $B | $M >/dev/null 2>&1
    printf 'dn: %s\nchangetype: modify\ndelete: memberUid\nmemberUid: zz.web\n' "$g" | $M >/dev/null 2>&1; done
  for d in $saved; do printf 'dn: %s\nchangetype: modify\nadd: member\nmember: %s\n' "$AG" "$d" | $M >/dev/null 2>&1; done
  inst >/dev/null; rm -rf $W; }
trap cleanup EXIT
for d in $saved; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$AG" "$d" | $M >/dev/null; done
out=$(inst); [ -s /etc/ltb-toolbox/setup-code ] && [ -s $ST ] && echo "$out" | grep -q "login_new.html" && t "no administrator: setup code created, installer points to the page" ok || t "setup opened" no "$out"
[ "$(stat -c '%U %a' /etc/ltb-toolbox/setup-code)" = "root 600" ] && t "setup code readable by root only" ok || t "code file mode" no "$(stat -c '%U %a' /etc/ltb-toolbox/setup-code)"
CODE=$(cat /etc/ltb-toolbox/setup-code)
curl -sk $R "https://$H/sso/setup.php?status" | grep -q '"open":true' && t "status: open" ok || t "status open" no
curl -sk $R "https://$H/sso/login.html" | grep -q 'id="setuplink"' && t "sign-in page has the First-time setup link" ok || t "link" no
post(){ curl -sk $R -o /dev/null -w '%{redirect_url}' "https://$H/sso/setup.php" --data-urlencode "code=$1" --data-urlencode "name=zz.web" --data-urlencode "password=$2" --data-urlencode "password2=$3"; }
r=$(post WRONG-CODE "$PW" "$PW"); echo "$r" | grep -q "error=code" && python3 -c "import json;assert json.load(open('$ST'))['attempts']==1" && t "wrong code refused and counted" ok || t "wrong code" no "$r"
r=$(post "$CODE" "$PW" "${PW}x"); echo "$r" | grep -q "error=differ" && t "different passwords refused" ok || t "differ" no "$r"
r=$(post "$CODE" "$PW" "$PW"); echo "$r" | grep -q "login.html?setup=1" && t "right code: administrator created, sent to sign-in" ok || t "create" no "$r"
e=$($Q -b "uid=zz.web,ou=users,$B" -s base objectClass uidNumber); echo "$e" | grep -q posixAccount && echo "$e" | grep -qE "uidNumber: 1[0-9]{6}" && $Q -b "$AG" -s base member | grep -qi "uid=zz.web" && $Q -b "cn=staff,ou=groups,$B" -s base member | grep -qi "uid=zz.web" && t "Linux login, in admins and staff" ok || t "entry/groups" no
C=$W/c; printf 'httpd_username=zz.web&httpd_password=%s' "$(printf %s "$PW" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $W/o "https://$H/servicedesk/index.php?page=welcome"; grep -q 'page=settings' $W/o && t "the new administrator signs in (Settings visible)" ok || t "sign in" no
curl -sk $R "https://$H/sso/setup.php?status" | grep -q '"open":false' && t "setup closed afterwards" ok || t "closed" no
r=$(post "$CODE" "$PW" "$PW"); echo "$r" | grep -q "error=closed" && t "code cannot be used again" ok || t "reuse" no "$r"
tail -n 6 /var/log/service-desk/audit.log | grep -q '"firstadmin zz.web","result":"created"' && tail -n 6 /var/log/service-desk/audit.log | grep -q '"wrongcode"' && t "audit lines" ok || t "audit" no
printf '{"hash":"x","expires":%s,"attempts":10}' "$(( $(date +%s) + 600 ))" > $ST; for d in $(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$AG" -s base member | sed -n 's/^member: //p'); do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$AG" "$d" | $M >/dev/null; done
curl -sk $R "https://$H/sso/setup.php?status" | grep -q '"open":false' && t "10 wrong codes lock the page" ok || t "lockout" no
echo "RESULT: $pass passed, $fail failed"
