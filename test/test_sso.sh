#!/bin/bash
# End-to-end check of the installer's site on this machine (root): sign-in, per-application rules.
# alice is in the admin group, bob is not. Their test passwords are random and removed at the end.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' "$1" "$B" "$(slappasswd -s "$2")" | $M >/dev/null; }
clearpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' "$1" "$B" | $M >/dev/null 2>&1; }
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }
PA=$(gen); PB=$(gen); setpw alice "$PA"; setpw bob "$PB"
CA=$(mktemp); CB=$(mktemp); trap 'clearpw alice; clearpw bob; rm -f $CA $CB' EXIT
login(){ printf 'httpd_username=%s&httpd_password=%s' "$2" "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null -w '%{http_code}' --data-binary @- https://$H/sso/dologin; }
get(){ curl -skL $R -c $1 -b $1 -o /tmp/sso.$$ -w '%{http_code} %{url_effective}' "https://$H$2"; }
code=$(curl -sk $R -o /dev/null -w '%{http_code} %{redirect_url}' https://$H/servicedesk/); echo "$code" | grep -q "/sso/login.html" && t "signed out: Service Desk sends to sign-in" ok || t "signed out" no "$code"
[ "$(login $CA alice wrong-password)" = 302 ] && ! get $CA /servicedesk/ | grep -q "/servicedesk/" && t "wrong password: not signed in" ok || t "wrong password" no
rm -f $CA; CA=$(mktemp)
login $CA alice "$PA" >/dev/null; r=$(get $CA /servicedesk/); grep -qi "search" /tmp/sso.$$ && echo "$r" | grep -q "/servicedesk/" && t "alice (admin group) gets Service Desk" ok || t "alice Service Desk" no "$r"
r=$(get $CA /directory/); echo "$r" | grep -q "^200 .*/directory/" && t "alice gets White Pages" ok || t "alice White Pages" no "$r"
login $CB bob "$PB" >/dev/null; r=$(get $CB /servicedesk/); grep -q "but Service Desk is only for its administrators and operators" /tmp/sso.$$ && grep -q 'href="/password/"' /tmp/sso.$$ && ! grep -qi "Password is incorrect\|M'identifier\|name=\"password\"" /tmp/sso.$$ && t "bob (not admin/operator) gets the clear 'not allowed' page with links, no password form" ok || t "bob refused page" no "$r"
r=$(get $CB /directory/); echo "$r" | grep -q "^200 .*/directory/" && t "bob gets White Pages" ok || t "bob White Pages" no "$r"
code=$(curl -sk $R -H "Auth-User: alice" -o /dev/null -w '%{http_code} %{redirect_url}' https://$H/servicedesk/); echo "$code" | grep -q "/sso/login.html" && t "forged Auth-User header ignored" ok || t "forged header" no "$code"
r=$(curl -sk $R -o /tmp/sso.$$ -w '%{http_code}' https://$H/password/); [ "$r" = 200 ] && grep -qi "password" /tmp/sso.$$ && t "password page open without sign-in" ok || t "password page" no "$r"
# every sign-in lands on the LDAP ToolBox page, also when it started from Service Desk
c=$(mktemp); curl -sk $R -c $c -b $c -o /dev/null "https://$H/servicedesk/index.php?page=searchall"
loc=$(printf 'httpd_username=alice&httpd_password=%s&httpd_location=/' "$(printf %s "$PA" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $c -b $c -o /dev/null -w '%{redirect_url}' -e "https://$H/servicedesk/index.php?page=searchall" --data-binary @- https://$H/sso/dologin)
curl -sk $R https://$H/sso/login.html | grep -q 'document.referrer' && t "sign-in page sends back to the referring app" no || { [ "${loc%/}" = "https://$H" ] && t "sign-in lands on the LDAP ToolBox page" ok || t "landing" no "$loc"; }
rm -f $c
# Service Desk's own Logout ends the single sign-on too
rm -f $CA; CA=$(mktemp); login $CA alice "$PA" >/dev/null; get $CA /servicedesk/ >/dev/null
r=$(get $CA "/servicedesk/index.php?page=logout"); r2=$(curl -sk $R -c $CA -b $CA -o /dev/null -w '%{redirect_url}' https://$H/servicedesk/)
echo "$r2" | grep -q "/sso/login.html" && t "Service Desk Logout signs out completely" ok || t "SD logout" no "$r / $r2"
rm -f $CA; CA=$(mktemp); login $CA alice "$PA" >/dev/null
r=$(get $CA /sso/logout); r2=$(curl -sk $R -c $CA -b $CA -o /dev/null -w '%{redirect_url}' https://$H/servicedesk/); echo "$r2" | grep -q "/sso/login.html" && t "sign out ends the session" ok || t "sign out" no "$r2"
# group list (fork, when switched on): the table header has as many columns as each data row
if grep -q '"use_groupmanagement": true' /var/lib/service-desk/settings.json 2>/dev/null; then
  rm -f $CA; CA=$(mktemp); login $CA alice "$PA" >/dev/null
  r=$(get $CA "/servicedesk/index.php?page=searchallgroups"); h=$(python3 -c "import re,sys;t=open('/tmp/sso.$$').read();th=re.search(r'<thead>(.*?)</thead>',t,re.S);print(len(re.findall(r'<th',th.group(1))) if th else 0)")
  d=$(curl -sk $R -c $CA -b $CA "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=search-api --data-urlencode action=searchallgroups --data-urlencode draw=1 --data-urlencode start=0 --data-urlencode length=5 | python3 -c "import json,sys;print(len(json.load(sys.stdin)['data'][0]))")
  [ "$h" = "$d" ] && t "group list: header and rows both $h columns" ok || t "group list columns" no "header $h, rows $d"
fi
# first admin made by the installer (password in /root/ltb-test/firstadmin.pw)
if [ -s /root/ltb-test/firstadmin.pw ]; then
  CF=$(mktemp); login $CF firstadmin "$(cat /root/ltb-test/firstadmin.pw)" >/dev/null; r=$(get $CF /servicedesk/)
  grep -qi "search" /tmp/sso.$$ && echo "$r" | grep -q "/servicedesk/" && t "installer's first admin signs in to Service Desk" ok || t "first admin" no "$r"; rm -f $CF /tmp/sso.$$
fi
# site additions: /etc/ltb-toolbox/apache.d/*.conf is read inside the HTTPS site and is outside the sign-in
grep -q '^\s*IncludeOptional /etc/ltb-toolbox/apache.d/\*.conf' /etc/apache2/sites-available/ltb-toolbox.conf && [ "$(stat -c '%U %a' /etc/ltb-toolbox/apache.d 2>/dev/null)" = "root 750" ] && t "site reads /etc/ltb-toolbox/apache.d (root 750)" ok || t "apache.d hook" no
# (the test folder is not in /tmp or /var/tmp: Apache runs with PrivateTmp)
HD=$(mktemp -d /var/www/ltbhook-test.XXXXXX); chmod 755 $HD; echo "hook-$$" > $HD/index.html; HF=/etc/ltb-toolbox/apache.d/zz-ltbtest-$$.conf
printf 'Alias /ltbtest-hook %s\n<Directory %s>\n    Require all granted\n</Directory>\n' $HD $HD > $HF
if apache2ctl configtest >/dev/null 2>&1 && systemctl reload apache2; then
  sleep 1; r=$(curl -sk $R "https://$H/ltbtest-hook/"); [ "$r" = "hook-$$" ] && t "an apache.d addition is served, without sign-in" ok || t "apache.d addition" no "$r"
  code=$(curl -sk $R -o /dev/null -w '%{redirect_url}' https://$H/servicedesk/); echo "$code" | grep -q "/sso/login.html" && t "Service Desk still behind the sign-in with an addition" ok || t "sign-in with addition" no "$code"
else t "apache.d addition loads" no "configtest/reload failed"; fi
rm -rf $HF $HD; apache2ctl configtest >/dev/null 2>&1 && systemctl reload apache2
echo "RESULT: $pass passed, $fail failed"
