#!/bin/bash
# After Service Desk's own sign-in step, back to the same page AND entry (dn). Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c; trap 'printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
DN=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("uid=carol,ou=users,dc=example,dc=com"))')
u=$(curl -skL $R -c $C -b $C -o $W/o -w '%{url_effective}' "https://$H/servicedesk/index.php?page=update&dn=$DN")
echo "$u" | grep -q "page=update&dn=" && ! grep -q "Entry identifier required" $W/o && t "first visit to Edit (fresh Service Desk session) lands on Edit for carol" ok || t "return to entry" no "$u"
u=$(curl -skL $R -o /dev/null -w '%{url_effective}' -c $W/x -b $W/x "https://$H/servicedesk/index.php?page=login&return_page=x%0d%0aLocation:evil")
echo "$u" | grep -qi evil && t "bad return page" no || t "bad return page ignored" ok
echo "RESULT: $pass passed, $fail failed"
