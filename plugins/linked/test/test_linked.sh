#!/bin/bash
# Linked accounts plugin (zones from linked_zones.json: admins -> .adm and .vpn twins, added here when missing
# with "ltb-toolbox-linked import", as a scripted rebuild would). Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; AG="cn=admins,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }; PA=$(gen)
W=$(mktemp -d); C=$W/c; O=$W/o
mem(){ printf 'dn: %s\nchangetype: modify\n%s: member\nmember: uid=%s,ou=users,%s\n' "$AG" "$1" "$2" $B | $M >/dev/null 2>&1; }
cleanup(){ for u in carol dave; do mem delete $u; done
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  /usr/local/sbin/ltb-toolbox-linked sync >/dev/null 2>&1
  # the twins this test made for carol and dave stay as closed leavers (by design); take them out so the
  # directory is left as found (a core-only check, e.g. run_without_plugins.sh, would report them)
  for u in carol dave; do for z in adm vpn; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "uid=$u.$z,ou=users,ou=$z,$B" 2>/dev/null; done; done
  /usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
/usr/local/sbin/ltb-toolbox-linked import "$(dirname "$(readlink -f "$0")")/linked_zones.json" >/dev/null || { echo "RESULT: 0 passed, 1 failed (zones not imported)"; exit 1; }
/usr/local/sbin/ltb-toolbox-linked sync >/dev/null
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PA")" | $M >/dev/null
AU=$($Q -b uid=alice,ou=users,$B -s base uidNumber | sed -n 's/^uidNumber: //p')
a=$($Q -b "uid=alice.adm,ou=users,ou=adm,$B" -s base uidNumber homeDirectory loginShell); v=$($Q -b "uid=alice.vpn,ou=users,ou=vpn,$B" -s base uidNumber)
echo "$a" | grep -q "uidNumber: $((AU+3000000))" && echo "$a" | grep -q "homeDirectory: /home/alice.adm" && echo "$v" | grep -q "uidNumber: $((AU+4000000))" && t "alice has both twins, numbers +3000000 / +4000000, own home" ok || t "twins" no "$a $v"
$Q -b "cn=adm-admins,ou=groups,ou=adm,$B" -s base member memberUid | grep -q "memberUid: alice.adm" && t "twin in its mirror group (member + memberUid)" ok || t "mirror" no
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
login $C alice "$PA"; g "page=display&dn=uid%3Dalice%2Cou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"
grep -q 'id="linked-accounts"' $O && grep -q 'alice.adm' $O && grep -q 'alice.vpn' $O && t "account page lists both linked accounts" ok || t "card" no
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
lp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedaccount" --data-urlencode "dn=uid=$1,ou=users,$B" --data-urlencode "zone=$2" --data-urlencode "token=$TOK" --data-urlencode "action=$3" --data-urlencode "mainpw=$PA" --data-urlencode "callerpw=$PA" "${@:4}"; }
zsync(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode action=sync --data-urlencode "callerpw=$PA"; }
u=$(lp alice adm setpassword --data-urlencode "password=$PA" --data-urlencode "password2=$PA"); [[ "$u" == *linkedpasswordsame* ]] && t "the main password is refused for a twin" ok || t "same refused" no "$u"
PT=$(gen); u=$(lp alice adm setpassword --data-urlencode "password=$PT" --data-urlencode "password2=$PT"); [[ "$u" == *linkedpasswordset* ]] && t "own twin password set" ok || t "set" no "$u"
ldapwhoami -x -H ldap://127.0.0.1 -D "uid=alice.adm,ou=users,ou=adm,$B" -y <(printf %s "$PT") >/dev/null 2>&1 && t "alice.adm signs in with its own password" ok || t "twin bind" no
u=$(lp bob adm setpassword --data-urlencode "password=$PT" --data-urlencode "password2=$PT"); [[ "$u" == *linkedselfonly* || "$u" == *linkednotfound* ]] && t "someone else's twin password refused (self only)" ok || t "self only" no "$u"
# membership change through Service Desk: closing happens at once; making waits for an administrator's
# "Bring in step now" (with their password) or the nightly run
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=update_group_membership --data-urlencode "userdn=uid=carol,ou=users,$B" --data-urlencode "dn=$AG" --data-urlencode checked=true
{ ! $Q -b "uid=carol.adm,ou=users,ou=adm,$B" -s base dn | grep -q ^dn: || $Q -b "uid=carol.adm,ou=users,ou=adm,$B" -s base pwdAccountLockedTime | grep -q 000001010000Z; } && ! $Q -b "cn=adm-admins,ou=groups,ou=adm,$B" -s base member | grep -qi "uid=carol.adm" && t "carol added to admins: no twin made or opened by the web server alone" ok || t "no make without admin" no
u=$(zsync); $Q -b "uid=carol.adm,ou=users,ou=adm,$B" -s base dn | grep -q ^dn: && $Q -b "uid=carol.vpn,ou=users,ou=vpn,$B" -s base dn | grep -q ^dn: && t "'Bring in step now' with the administrator's password: both twins made" ok || t "sync on add" no "$u"
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=update_group_membership --data-urlencode "userdn=uid=carol,ou=users,$B" --data-urlencode "dn=$AG" --data-urlencode checked=false
$Q -b "uid=carol.adm,ou=users,ou=adm,$B" -s base pwdAccountLockedTime | grep -q 000001010000Z && ! $Q -b "cn=adm-admins,ou=groups,ou=adm,$B" -s base member | grep -qi "uid=carol.adm" && t "carol removed: twins closed (leaver lock) and out of the mirror group" ok || t "leaver" no
u=$(lp carol adm unlock); [[ "$u" == *linkedleaver* ]] && t "a leaver lock cannot be unlocked" ok || t "leaver unlock" no "$u"
printf 'dn: uid=alice.adm,ou=users,ou=adm,%s\nchangetype: modify\nreplace: pwdAccountLockedTime\npwdAccountLockedTime: 20261125120000Z\n' $B | $M >/dev/null
u=$(lp alice adm unlock); [[ "$u" == *linkedunlocked* ]] && ! $Q -b "uid=alice.adm,ou=users,ou=adm,$B" -s base pwdAccountLockedTime | grep -q pwdAccount && t "a failed-password lock is unlocked" ok || t "unlock" no "$u"
# disabled person -> twins closed; enabled -> opened again
mem add dave; /usr/local/sbin/ltb-toolbox-linked sync >/dev/null
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=disableaccount" --data-urlencode "dn=uid=dave,ou=users,$B"
$Q -b "uid=dave.adm,ou=users,ou=adm,$B" -s base pwdAccountLockedTime | grep -q 000001010000Z && t "dave disabled: his twins are closed" ok || t "disable closes" no
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=enableaccount" --data-urlencode "dn=uid=dave,ou=users,$B"
zsync >/dev/null; ! $Q -b "uid=dave.adm,ou=users,ou=adm,$B" -s base pwdAccountLockedTime | grep -q pwdAccount && t "dave enabled: his twins open again (after 'Bring in step now')" ok || t "enable opens" no
mem delete dave; /usr/local/sbin/ltb-toolbox-linked sync >/dev/null; [ "$(/usr/local/sbin/ltb-toolbox-linked sync)" = "in step" ] && t "nightly sync: in step when nothing changed" ok || t "in step" no
# the helper on an ARGON2 hash (what the directory server/the second directory server store): same -> 0, different -> 1
# slapd must know ARGON2 (as on the directory server/the second directory server), else it stores an SSHA hash of the {ARGON2} text
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config "(olcModuleLoad=*argon2*)" dn | grep -q ^dn: || \
  printf 'dn: %s\nchangetype: modify\nadd: olcModuleLoad\nolcModuleLoad: argon2\n' "$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config '(objectClass=olcModuleList)' dn | sed -n 's/^dn: //p' | head -1)" | $M >/dev/null 2>&1
PB=$(gen); HB=$(slappasswd -o module-load=argon2 -h '{ARGON2}' -s "$PB" 2>/dev/null)
if [ -n "$HB" ]; then
  printf 'dn: uid=bob,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$HB" | $M >/dev/null
  printf '%s\n' "$PB" | /usr/local/sbin/ltb-toolbox-linked same "uid=bob,ou=users,$B"; r1=$?
  printf '%s\n' "x$PB" | /usr/local/sbin/ltb-toolbox-linked same "uid=bob,ou=users,$B"; r2=$?
  printf 'dn: uid=bob,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null
  [ $r1 = 0 ] && [ $r2 = 1 ] && t "password check on an ARGON2 hash (same / different)" ok || t "argon2 check" no "$r1 $r2"
else t "ARGON2 hash could not be made here (slappasswd argon2 module)" no; fi
sudo -u www-data sudo -n /usr/local/sbin/ltb-toolbox-linked same "uid=nobody-here,ou=users,$B" </dev/null >/dev/null 2>&1; [ $? -le 2 ] && sudo -u www-data sudo -n -l 2>/dev/null | grep -q "ltb-toolbox-linked same" && t "the web server may run only that check as root" ok || t "sudo rule" no
echo "RESULT: $pass passed, $fail failed"
