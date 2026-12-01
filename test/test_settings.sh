#!/bin/bash
# Settings page (Service Desk fork) on this machine, as alice (admin group). Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; F=/var/lib/service-desk/settings.json
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
C=$(mktemp); O=$(mktemp); trap 'printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -f $C $O' EXIT
cp -p $F $F.testsave 2>/dev/null || true; rm -f $F
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
g "page=welcome"; grep -q 'page=settings' $O && t "Settings in the menu for the admin group" ok || t "Settings menu" no
grep -q 'page=create"' $O && t "Create entry offered (default on)" ok || t "create default" no
g "page=settings"; n=$(grep -c 'role="switch"' $O); [ "$n" -ge 30 ] && t "settings page lists $n switches" ok || t "switch list" no "($n)"
TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | sed -E 's/.*value="([0-9a-f]+)"/\1/')
ARGS=(--data-urlencode "token=$TOKEN"); for k in $(grep -oE 'name="s\[[a-z_]+\]" value="1" checked' $O | sed -E 's/name="s\[([a-z_]+)\].*/\1/'); do [ "$k" = use_create ] || ARGS+=(--data-urlencode "s[$k]=1"); done
# choices (identifier format, theme) sent as shown, so only the switch changes
for c in $(grep -oE 'name="c\[[a-z_]+\]"' $O | sed -E 's/name="c\[([a-z_]+)\]"/\1/'); do v=$(python3 - "$O" "$c" <<'PY2'
import re,sys
p=open(sys.argv[1]).read(); m=re.search(r'name="c\[%s\]"[^>]*>(.*?)</select>' % sys.argv[2], p, re.S)
s=re.search(r'<option value="([^"]*)"[^>]*selected', m.group(1)) if m else None
print(s.group(1) if s else "")
PY2
); ARGS+=(--data-urlencode "c[$c]=$v"); done
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=settings" "${ARGS[@]}")
echo "$r" | grep -q settingssaved && t "switch Create entry off: saved" ok || t "save" no "$r"
python3 -c "import json;d=json.load(open('$F'));assert d=={'use_create':False},d" 2>/dev/null && t "file holds only the change ({use_create: false})" ok || t "file content" no "$(cat $F 2>/dev/null)"
stat -c '%U %a' $F | grep -q "^www-data 640$" && t "file www-data 0640" ok || t "file mode" no "$(stat -c '%U %a' $F)"
g "page=welcome"; grep -q 'page=create"' $O && t "Create entry gone after save" no || t "Create entry gone after save" ok
code=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=create"); g "page=create"; grep -q 'name="identifier' $O && t "create page refused when off" no || t "create page refused when off" ok
r=$(curl -sk $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=settings" --data-urlencode token=bad --data-urlencode "s[use_create]=1"); grep -q "expired" $O && python3 -c "import json;assert json.load(open('$F'))=={'use_create':False}" && t "wrong form token refused" ok || t "token" no
AL=$(cd /opt/ltb-toolbox/service-desk/htdocs && php -r 'include "../conf/config.inc.php"; echo $audit_log_file;'); [ -n "$AL" ] && tail -n 5 "$AL" 2>/dev/null | grep -q '"updatesettings".*use_create off' && t "audit line for the change" ok || t "audit" no "($AL)"
g "page=settings"; TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | sed -E 's/.*value="([0-9a-f]+)"/\1/')
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=settings" --data-urlencode "token=$TOKEN" --data-urlencode action=reset)
python3 -c "import json;assert json.load(open('$F'))=={}" 2>/dev/null && g "page=welcome" && grep -q 'page=create"' $O && t "back to defaults restores Create entry" ok || t "reset" no "$r $(cat $F)"
echo '{"use_create": false, "ldap_url": "ldap://evil", "use_delete": "yes"}' > $F; chown www-data:www-data $F
g "page=welcome"; grep -q 'page=create"' $O && t "hand-edited file: create still off" no || t "hand-edited file: known boolean applied" ok
grep -q 'page=delete\|Delete' $O; echo '{}' > $F
[ -f $F.testsave ] && mv $F.testsave $F
echo "RESULT: $pass passed, $fail failed"
