#!/bin/bash
# Names typed all lower / all upper case are capitalised on Create entry and Edit; mixed case kept. Root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ for d in $($Q -b ou=users,$B "(|(sn=O'Brien-Smith)(sn=McDonald)(sn=o'brien-smith))" 1.1 | sed -n 's/^dn: //p'); do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d"; done
  printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" $B | $M >/dev/null 2>&1; rm -rf $W
  /usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1; }   # memberUid of the deleted test people
trap cleanup EXIT
r=$(php -r 'require "/opt/ltb-toolbox/service-desk/lib/names.inc.php"; foreach (array("jane","DOE","o'"'"'brien","smith-jones","McDonald","de la cruz","élodie") as $n) echo name_fix_case($n), "|";')
[ "$r" = "Jane|Doe|O'Brien|Smith-Jones|McDonald|De La Cruz|Élodie|" ] && t "rule: lower/upper capitalised, mixed kept (incl. accents, hyphen, apostrophe)" ok || t "rule" no "$r"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=create"   # opens the Service Desk session
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=create" --data-urlencode action=createentry --data-urlencode "create_branch=ou=users,$B" --data-urlencode "firstname0=zoe" --data-urlencode "lastname0=o'brien-smith" --data-urlencode "mail0=zoe.obs@example.com"
e=$($Q -b ou=users,$B "(mail=zoe.obs@example.com)" givenName sn cn uid)
echo "$e" | grep -q "^givenName: Zoe$" && echo "$e" | grep -q "^sn: O'Brien-Smith$" && t "Create entry stores Zoe O'Brien-Smith" ok || t "create" no "$(echo "$e" | tr '\n' ' ')"
echo "$e" | grep -qE "^uid: [^A-Z]+$" && t "identifier stays lower case ($(echo "$e" | sed -n 's/^uid: //p'))" ok || t "identifier case" no
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=create" --data-urlencode action=createentry --data-urlencode "create_branch=ou=users,$B" --data-urlencode "firstname0=Ian" --data-urlencode "lastname0=McDonald" --data-urlencode "mail0=ian.mcd@example.com"
$Q -b ou=users,$B "(mail=ian.mcd@example.com)" sn | grep -q "^sn: McDonald$" && t "mixed case kept (McDonald)" ok || t "mixed" no
echo "RESULT: $pass passed, $fail failed"
