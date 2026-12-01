#!/bin/bash
# Disable/enable (fork, stock OpenLDAP: permanent lock + disabled-accounts group) and manual lock. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; G="cn=disabled-accounts,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $1 $B "$(slappasswd -s "$2")" | $M >/dev/null; }
PA=$(gen); PC=$(gen); setpw alice "$PA"; setpw carol "$PC"
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ for u in alice carol; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done
  for u in carol dave; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: pwdAccountLockedTime\n' $u $B | $M >/dev/null 2>&1
    printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=%s,ou=users,%s\n' $G $u $B | $M >/dev/null 2>&1; done; rm -rf $W; }
trap cleanup EXIT
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
canlogin(){ local c=$W/l$RANDOM; login $c $1 "$2"; curl -skL $R -c $c -b $c -o /dev/null -w '%{url_effective}' https://$H/directory/ | grep -q "/directory/"; }
login $C alice "$PA"
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
post(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=$1" --data-urlencode "dn=uid=$2,ou=users,$B" "${@:3}"; }
CD=$(python3 -c 'import urllib.parse;print(urllib.parse.quote("uid=carol,ou=users,dc=example,dc=com"))')
$Q -b "$G" -s base dn | grep -q ^dn: && t "disabled-accounts group exists" ok || t "group" no
canlogin carol "$PC" && t "carol can sign in before" ok || t "carol before" no
g "page=display&dn=$CD"; grep -q 'fa-user-slash' $O && t "account page offers Disable" ok || t "Disable button" no
r=$(post disableaccount carol); 
$Q -b uid=carol,ou=users,$B -s base pwdAccountLockedTime | grep -q "000001010000Z" && $Q -b "$G" -s base member | grep -qi "member: uid=carol,ou=users" && t "disable: permanent lock + group member" ok || t "disable" no "$r"
$Q -b "$G" -s base memberUid | grep -qx "memberUid: carol" && t "disable: memberUid in step (hybrid group)" ok || t "disable memberUid" no "$($Q -b "$G" -s base memberUid | tr '\n' ' ')"
g "page=display&dn=$CD"; (grep -qi "account is disabled\|accountdisabled\|is disabled" $O && ! grep -qi "account is locked" $O) && t "account page: Disabled, not Locked" ok || t "display status" no "$(grep -oiE 'account is [a-z ]+' $O | sort -u | tr '\n' ';')"
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=search-api --data-urlencode action=$1 --data-urlencode draw=1 --data-urlencode start=0 --data-urlencode length=100; }
api searchdisabled | grep -q 'carol' && t "Disabled accounts dashboard lists carol" ok || t "disabled dashboard" no
api searchlocked | grep -q 'carol' && t "Locked dashboard leaves carol out" no || t "Locked dashboard leaves carol out" ok
r=$(post unlockaccount carol); $Q -b uid=carol,ou=users,$B -s base pwdAccountLockedTime | grep -q "000001010000Z" && t "Unlock refused for a disabled account" ok || t "unlock refused" no "$r"
canlogin carol "$PC" && t "disabled carol cannot sign in" no || t "disabled carol cannot sign in" ok
r=$(post enableaccount carol)
! $Q -b uid=carol,ou=users,$B -s base pwdAccountLockedTime | grep -q pwdAccountLockedTime && ! $Q -b "$G" -s base member | grep -qi "uid=carol" && t "enable: lock cleared, out of the group" ok || t "enable" no "$r"
! $Q -b "$G" -s base memberUid | grep -qx "memberUid: carol" && t "enable: memberUid removed too" ok || t "enable memberUid" no
$Q -b "$G" -s base member | grep -q "member: $G" && t "empty group keeps its own DN as member" ok || t "group placeholder" no "$($Q -b "$G" -s base member)"
canlogin carol "$PC" && t "carol signs in again after Enable" ok || t "carol after enable" no
r=$(post lockaccount dave); api searchlocked | grep -q dave && ! $Q -b "$G" -s base member | grep -qi "uid=dave" && t "manual lock of dave: locked, not disabled" ok || t "manual lock" no "$r"
r=$(post unlockaccount dave); $Q -b uid=dave,ou=users,$B -s base pwdAccountLockedTime | grep -q pwdAccountLockedTime && t "unlock dave" no "$r" || t "unlock dave works" ok
tail -n 8 /var/log/service-desk/audit.log | grep -q '"disableaccount"' && tail -n 8 /var/log/service-desk/audit.log | grep -q '"enableaccount"' && t "audit lines" ok || t "audit" no
# the disabled-accounts group is add-only on its page: no Remove, and a removal through the page's API is refused
GE=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$G")
printf 'dn: %s\nchangetype: modify\nadd: member\nmember: uid=dave,ou=users,%s\n' "$G" $B | $M >/dev/null 2>&1
g "page=display&dn=$GE"; ! grep -q 'group-member-remove' $O && grep -q 'id="group-member-search"' $O && t "disabled group page: members can be added, not removed" ok || t "add-only page" no
curl -sk $R -c $C -b $C -o $O "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=update_group_membership --data-urlencode "userdn=uid=dave,ou=users,$B" --data-urlencode "dn=$G" --data-urlencode checked=false
$Q -b "$G" -s base member | grep -qi "uid=dave," && t "removal through the group page refused" ok || t "add-only api" no "$(head -c 200 $O)"
printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=dave,ou=users,%s\n' "$G" $B | $M >/dev/null 2>&1
echo "RESULT: $pass passed, $fail failed"
