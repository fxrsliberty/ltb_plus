#!/bin/bash
# Identifier format (Service Desk fork) on this machine, as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; F=/var/lib/service-desk/settings.json
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
cp -p $F /root/ltb-test/settings.save 2>/dev/null || echo '{}' > /root/ltb-test/settings.save
C=$(mktemp); O=$(mktemp)
cleanup(){ trap "/usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1" RETURN; for u in zoe.cote zoe.cote2; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "uid=$u,ou=users,$B" 2>/dev/null; done
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  cp -p /root/ltb-test/settings.save $F; chown www-data:www-data $F; rm -f $C $O; }
trap cleanup EXIT
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
token(){ grep -oE 'name="token" value="[0-9a-f]+"' $O | sed -E 's/.*value="([0-9a-f]+)"/\1/'; }
onargs(){ for k in $(grep -oE 'name="s\[[a-z_]+\]" value="1" checked' $O | sed -E 's/name="s\[([a-z_]+)\].*/\1/'); do printf -- '--data-urlencode\0s[%s]=1\0' $k; done; }
g "page=settings"; grep -q 'name="c\[create_identifier_format\]"' $O && t "Settings offers the identifier format" ok || t "choice on page" no
mapfile -d '' ON < <(onargs)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=settings" --data-urlencode "token=$(token)" "${ON[@]}" --data-urlencode "c[create_identifier_format]=evil.format"
python3 -c "import json;a=json.load(open('/root/ltb-test/settings.save')).get('create_identifier_format');b=json.load(open('$F')).get('create_identifier_format');assert a==b,(a,b)" && t "unknown format refused (value unchanged)" ok || t "unknown format" no "$(cat $F)"
g "page=settings"; mapfile -d '' ON < <(onargs)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=settings" --data-urlencode "token=$(token)" "${ON[@]}" --data-urlencode "c[create_identifier_format]="
g "page=settings"; mapfile -d '' ON < <(onargs)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=settings" --data-urlencode "token=$(token)" "${ON[@]}" --data-urlencode "c[create_identifier_format]=first.last"
python3 -c "import json;d=json.load(open('$F'));assert d.get('create_identifier_format')=='first.last',d" && t "format first.last saved" ok || t "save format" no "$(cat $F)"
g "page=create"; grep -q 'id="identifier-preview" data-format="first.last"' $O && t "create form shows the preview, no typing field" ok || t "preview" no
mk(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=create" --data-urlencode action=createentry --data-urlencode "create_branch=ou=users,$B" --data-urlencode "firstname0=$1" --data-urlencode "lastname0=$2" --data-urlencode "identifier0=ignored" --data-urlencode "mail0=$3"; }
mk "Zoë" "Côté" zoe1@example.com >/dev/null
$Q -b ou=users,$B "(uid=zoe.cote)" dn | grep -q "^dn: uid=zoe.cote,ou=users" && t "Zoë Côté -> zoe.cote (accents removed, typed value ignored)" ok || t "zoe.cote" no "$($Q -b ou=users,$B '(sn=C*)' uid | grep uid:)"
mk "Zoe" "Cote" zoe2@example.com >/dev/null
$Q -b ou=users,$B "(uid=zoe.cote2)" dn | grep -q "^dn:" && t "second Zoe Cote -> zoe.cote2" ok || t "zoe.cote2" no
AL=/var/log/service-desk/audit.log; tail -n 8 $AL | grep -q 'create_identifier_format first.last' && t "audit line for the format change" ok || t "audit" no
echo "RESULT: $pass passed, $fail failed"
