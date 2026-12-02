#!/bin/bash
# ltb-toolbox-admin and the installer's administrator check. Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; AG="cn=admins,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W; printf %s "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!" > $W/pw
saved=$($Q -b "$AG" -s base member | sed -n 's/^member: //p')
# removed as ltb-toolbox-admin remove does: plugins' admin-removed hooks first (their accounts go along)
cleanup(){ for h in /usr/local/lib/ltb-toolbox/hooks/admin-removed.d/*; do [ -x "$h" ] && "$h" "uid=zz.admin,ou=users,$B" >/dev/null 2>&1; done
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "uid=zz.admin,ou=users,$B" 2>/dev/null
  for g in "$AG" "cn=staff,ou=groups,$B"; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=zz.admin,ou=users,%s\n' "$g" $B | $M >/dev/null 2>&1
    printf 'dn: %s\nchangetype: modify\ndelete: memberUid\nmemberUid: zz.admin\n' "$g" | $M >/dev/null 2>&1; done
  for d in $saved; do printf 'dn: %s\nchangetype: modify\nadd: member\nmember: %s\n' "$AG" "$d" | $M >/dev/null 2>&1; done; rm -rf $W; }
trap cleanup EXIT
[ -x /usr/local/sbin/ltb-toolbox-admin ] && t "utility installed" ok || t "utility installed" no
out=$(ltb-toolbox-admin --name zz.admin --password-file $W/pw 2>&1); echo "$out" | grep -q "already exists" && ! $Q -b ou=users,$B "(uid=zz.admin)" dn | grep -q ^dn: && t "refuses while an administrator exists (one-time)" ok || t "one-time refusal" no "$out"
for d in $saved; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$AG" "$d" | $M >/dev/null; done
out=$(bash /root/ltb-test/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file /root/ltb-test/servicedesk.pw --admin-group $AG --service-desk-fork /root/ltb-test/sd-fork --ltb-common /root/ltb-test/ltb-common 2>&1 < /dev/null | tail -3)
echo "$out" | grep -q "run  sudo ltb-toolbox-admin" && t "installer without an administrator says how to create one" ok || t "installer message" no "$out"
out=$(ltb-toolbox-admin --name zz.admin --password-file $W/pw 2>&1)
e=$($Q -b "uid=zz.admin,ou=users,$B" -s base objectClass uidNumber gidNumber)
echo "$e" | grep -q posixAccount && echo "$e" | grep -qE "uidNumber: 1[0-9]{6}" && t "creates the administrator with a Linux login in the people block" ok || t "admin entry" no "$out"
$Q -b "$AG" -s base member | grep -qi "uid=zz.admin" && $Q -b "cn=staff,ou=groups,$B" -s base member | grep -qi "uid=zz.admin" && t "in admins and staff" ok || t "groups" no
echo "$out" | grep -q "Sign in at https://" && t "prints the sign-in address" ok || t "address" no
C=$W/c; printf 'httpd_username=zz.admin&httpd_password=%s' "$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(open(sys.argv[1]).read()),end="")' $W/pw)" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $W/o "https://$H/servicedesk/index.php?page=welcome"; grep -q 'page=settings' $W/o && t "the new administrator signs in to Service Desk (Settings visible)" ok || t "sign in" no
printf %s "different-password-123" > $W/pw2; out=$(ltb-toolbox-admin --name zz.admin --password-file $W/pw2 --recover 2>&1)
echo "$out" | grep -q "password kept" && ldapwhoami -x -H ldap://127.0.0.1 -D "uid=zz.admin,ou=users,$B" -y $W/pw >/dev/null 2>&1 && t "existing person: password kept" ok || t "password kept" no "$out"
( umask 077; printf %s "weakpassword" > $W/pw3 ); out=$(ltb-toolbox-admin --name zz.weak --password-file $W/pw3 --recover 2>&1)
echo "$out" | grep -q "refused this password" && ! $Q -b ou=users,$B "(uid=zz.weak)" dn | grep -q ^dn: && t "weak password refused, nothing left behind" ok || t "weak password" no "$out"
( umask 077; printf %s "allsmallletters123" > $W/pw3 ); out=$(ltb-toolbox-admin --name zz.weak --password-file $W/pw3 --recover 2>&1)
echo "$out" | grep -q "refused this password" && ! $Q -b ou=users,$B "(uid=zz.weak)" dn | grep -q ^dn: && t "2-class password refused (quality applies to the utility too)" ok || t "quality via utility" no "$out"
echo "RESULT: $pass passed, $fail failed"
