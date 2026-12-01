#!/bin/bash
# Accounts outside the user branch (service accounts): the person pages act on them; never on the sign-in account. Root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; S="uid=zz.svc,ou=services,$B"
W=$(mktemp -d); C=$W/c; O=$W/o
trap 'ldapdelete -Q -Y EXTERNAL -H ldapi:/// "'$S'" >/dev/null 2>&1; printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
printf 'dn: %s\nobjectClass: inetOrgPerson\nuid: zz.svc\ncn: Zz Svc\nsn: Svc\ndescription: test service account\n' "$S" | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
enc(){ python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$1"; }
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=display&dn=$(enc "$S")"; grep -q "zz.svc" $O && ! grep -qi "no entries found\|noentriesfound" $O && t "a service account opens on the account page" ok || t "svc display" no
BD=$(sed -n 's/^\$ldap_binddn = .\(.*\).;$/\1/p' /etc/service-desk/config.inc.local.php)
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=display&dn=$(enc "$BD")"; grep -qi "No entries found" $O && t "Service Desk's own sign-in account is never opened" ok || t "bind dn refused" no
curl -sk $R -c $C -b $C -o $O "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=update_group_membership --data-urlencode "userdn=$S" --data-urlencode "dn=cn=staff,ou=groups,$B" --data-urlencode checked=true
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=staff,ou=groups,$B -s base member | grep -qi "uid=zz.svc," && t "a service account can be added to a group" ok || t "svc member" no "$(head -c 200 $O)"
printf "dn: cn=staff,ou=groups,%s\nchangetype: modify\ndelete: member\nmember: %s\n-\ndelete: memberUid\nmemberUid: zz.svc\n" $B "$S" | $M >/dev/null 2>&1; /usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1
echo "RESULT: $pass passed, $fail failed"
