#!/bin/bash
# Password quality (ppm on the default policy). Passwords are set the way the applications do (password
# modify operation, checked by the directory). Run as root on the server.
set -u
B=dc=example,dc=com; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; D="uid=carol,ou=users,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
W=$(mktemp -d); trap 'printf "dn: %s\nchangetype: modify\ndelete: userPassword\n-\ndelete: pwdHistory\n" "'$D'" | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
P="cn=default,ou=policies,$B"
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$P" -s base pwdUseCheckModule | grep -q "pwdUseCheckModule: TRUE" && t "default policy uses the quality module" ok || t "policy uses ppm" no
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config "(olcPPolicyCheckModule=*)" olcPPolicyCheckModule | grep -q ppm.so && t "overlay loads ppm.so" ok || t "overlay check module" no
# as the Service Desk account (write, not manage: local root manages and is never quality-checked)
try(){ ( umask 077; printf %s "$1" > $W/p ); ldappasswd -x -H ldap://127.0.0.1 -D "cn=servicedesk,ou=services,$B" -y /root/ltb-test/servicedesk.pw -T $W/p "$D" >$W/e 2>&1; }
try "alllowercase12letters" && t "only lower case + digits refused" no || t "only lower case + digits refused (2 of 4 classes)" ok
try "Carolina-Road-77x" && t "password with the person's name refused" no || t "password with the person's name (carol) refused" ok
try "Monkey123456!" && t "dictionary-based password refused" no "$(cat $W/e)" || { grep -qE "quality|too weak" $W/e && t "dictionary-based password refused (cracklib: too simplistic)" ok || t "dictionary refusal reason" no "$(cat $W/e)"; }
try "Short1!a" && t "under 12 characters refused" no || t "under 12 characters refused" ok
S="Tq7#mWz9-pLr4$(head -c 3 /dev/urandom | base64 | tr -dc A-Za-z0-9)"
try "$S" && t "strong password accepted" ok || t "strong password" no "$(cat $W/e)"
curl -sk --resolve "$(hostname -f):443:127.0.0.1" "https://$(hostname -f)/password/" | grep -qiE "3 .*(4|four)|complexity|classes" && t "change-password page shows the class rule" ok || t "SSP shows the rule" no
echo "RESULT: $pass passed, $fail failed"
