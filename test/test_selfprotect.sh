#!/bin/bash
# Self-protection: Disable, Lock and Delete refuse the signed-in person's own account and the last administrator
# (member of the admin group, neither disabled nor permanently locked; a temporary lockout still counts) -- on the
# page (no button) and on the server; an administrators group that cannot be read refuses. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; G="cn=disabled-accounts,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
AG=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $admin_group;')
OPS=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $operators_group;')
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $1 $B "$(slappasswd -s "$2")" | $M >/dev/null; }
mod(){ printf 'dn: %s\nchangetype: modify\n%s: %s\n%s: %s\n' "$1" "$2" "$3" "$3" "$4" | $M >/dev/null 2>&1; }
PA=$(gen); PC=$(gen); setpw alice "$PA"; setpw carol "$PC"
W=$(mktemp -d); O=$W/o; CF=/etc/service-desk/config.inc.local.php; cp -p $CF $W/cf
undisable(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: pwdAccountLockedTime\n' $1 $B | $M >/dev/null 2>&1; mod "$G" delete member "uid=$1,ou=users,$B"; mod "$G" delete memberUid $1; }
cleanup(){ for u in alice carol; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done
  for u in alice bob; do undisable $u; done
  [ -s $W/ag ] && { printf 'dn: %s\nchangetype: modify\nreplace: member\n' "$AG"; cat $W/ag; } | $M >/dev/null 2>&1
  cmp -s $W/cf $CF || cat $W/cf > $CF
  mod "$OPS" delete member "uid=carol,ou=users,$B"; rm -rf $W; }
trap cleanup EXIT
[ -n "$AG" ] && [ -n "$OPS" ] || { echo "RESULT: 0 passed, 1 failed (no admin / operators group configured)"; exit 1; }
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
enc(){ python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "$1"; }
g(){ curl -skL $R -c $1 -b $1 -o $O "https://$H/servicedesk/index.php?page=display&dn=$(enc "$2")"; }
post(){ curl -sk $R -c $1 -b $1 -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=$2" --data-urlencode "dn=$3"; }
disabled(){ $Q -b "$G" -s base member | grep -qi "member: $1\$"; }
locked(){ $Q -b "$1" -s base pwdAccountLockedTime | grep -q ^pwdAccountLockedTime; }
exists(){ $Q -b "$1" -s base dn 2>/dev/null | grep -q ^dn:; }
A="uid=alice,ou=users,$B"; BOB="uid=bob,ou=users,$B"; CA=$W/a; CC=$W/c
$Q -b "$AG" -s base member | grep -qi "member: $A\$" && t "alice is an administrator (fixture)" ok || t "fixture admin" no
login $CA alice "$PA"
# the administrators group holds alice alone during the test (put back afterwards)
$Q -b "$AG" -s base member | grep '^member: ' > $W/ag
printf 'dn: %s\nchangetype: modify\nreplace: member\nmember: %s\n' "$AG" "$A" | $M >/dev/null

# (a) your own account, signed in as alice (an administrator)
g $CA "$A"; grep -q 'id="disable-protected"' $O && grep -q 'You cannot disable your own account' $O && ! grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O \
  && t "own account page: no Disable button, the reason instead" ok || t "own page disable" no
grep -q 'id="lock-protected"' $O && ! grep -qE 'fa-lock( me-2)?"></i> ?Lock account' $O && t "own account page: no Lock button" ok || t "own page lock" no
grep -q 'id="delete-protected"' $O && ! grep -q "data-bs-target=\"#delete" $O && t "own account page: Delete shown disabled" ok || t "own page delete" no
u=$(post $CA disableaccount "$A"); ! disabled "$A" && ! locked "$A" && [[ "$u" == *disableaccountresult=selfdisableforbidden* ]] && t "server refuses disabling your own account" ok || t "self disable" no "$u"
curl -skL $R -c $CA -b $CA -o $O "$u"; grep -q 'id="protect-refused"' $O && grep -q 'You cannot disable your own account' $O && t "the refusal is said on the account page" ok || t "refusal shown" no
u=$(post $CA disableaccount "uid=alice, ou=users, $B"); ! disabled "$A" && ! locked "$A" && t "your own DN written differently (spaces) is refused too" ok || t "self dn variant" no "$u"
u=$(post $CA lockaccount "$A"); ! locked "$A" && [[ "$u" == *lockaccountresult=selflockforbidden* ]] && t "server refuses locking your own account" ok || t "self lock" no "$u"
u=$(post $CA delete "$A"); exists "$A" && [[ "$u" == *page=display*deleteaccountresult=selfdeleteforbidden* ]] && t "server refuses deleting your own account (back to the account page)" ok || t "self delete" no "$u"
r=$(curl -sk $R -c $CA -b $CA "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=directory_tree --data-urlencode op=entry --data-urlencode "dn=$A" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("deletenote",""))')
[ "$r" = "You cannot delete your own account" ] && t "Directory Tree: Delete of your own account shown disabled" ok || t "tree self" no "$r"
g $CA "uid=carol,ou=users,$B"; grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O && ! grep -q 'id="disable-protected"' $O && t "someone else's account still offers Disable" ok || t "other offered" no

# (b) the last administrator, signed in as carol (an operator: may Disable / Lock, is no administrator)
mod "$OPS" add member "uid=carol,ou=users,$B"; login $CC carol "$PC"
g $CC "$A"; grep -q 'id="disable-protected"' $O && grep -q 'This is the last administrator: add another administrator first' $O && ! grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O \
  && t "last administrator's page: no Disable button, the reason instead" ok || t "last admin page" no "$(grep -c 'Search people' $O)"
u=$(post $CC disableaccount "$A"); ! disabled "$A" && ! locked "$A" && [[ "$u" == *disableaccountresult=lastadminforbidden* ]] && t "server refuses disabling the last administrator" ok || t "last admin disable" no "$u"
u=$(post $CC lockaccount "$A"); ! locked "$A" && [[ "$u" == *lockaccountresult=lastadminforbidden* ]] && t "server refuses locking the last administrator" ok || t "last admin lock" no "$u"
mod "$AG" add member "$BOB"
g $CC "$A"; grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O && ! grep -q 'id="disable-protected"' $O && t "with a second administrator, Disable is offered again" ok || t "two admins" no
# a disabled administrator does not count
$M >/dev/null 2>&1 <<L
dn: $BOB
changetype: modify
replace: pwdAccountLockedTime
pwdAccountLockedTime: 000001010000Z
L
mod "$G" add member "$BOB"
u=$(post $CC disableaccount "$A"); ! disabled "$A" && [[ "$u" == *disableaccountresult=lastadminforbidden* ]] && t "a disabled second administrator does not count" ok || t "disabled admin counted" no "$u"
undisable bob
# a permanently locked administrator (Lock: ppolicy's permanent value) does not count either
plock(){ printf 'dn: %s\nchangetype: modify\nreplace: pwdAccountLockedTime\npwdAccountLockedTime: %s\n' "$1" "$2" | $M >/dev/null 2>&1; }
plock "$BOB" 000001010000Z
u=$(post $CC disableaccount "$A"); ! disabled "$A" && [[ "$u" == *disableaccountresult=lastadminforbidden* ]] && t "a permanently locked second administrator does not count" ok || t "locked admin counted" no "$u"
# a temporary lockout after failed binds (a real time, expires per pwdLockoutDuration) still counts
plock "$BOB" "$(date -u +%Y%m%d%H%M%SZ)"
g $CC "$A"; grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O && ! grep -q 'id="disable-protected"' $O && t "a temporarily locked second administrator still counts (Disable offered)" ok || t "temp locked admin" no
undisable bob
# the administrators group cannot be read (here: the configuration names an entry that does not exist) -> refused
sed -i "s|^\$admin_group = .*|\$admin_group = 'cn=no-such-group,ou=groups,$B';|" $CF; sleep 3
g $CC "$BOB"; grep -q 'id="disable-protected"' $O && grep -q 'Cannot check the administrators group: try again later' $O && ! grep -qE 'fa-user-slash( me-2)?"></i> ?Disable account' $O \
  && t "administrators group unreadable: no Disable button, the reason instead" ok || t "unreadable page" no
u=$(post $CC disableaccount "$BOB"); ! disabled "$BOB" && ! locked "$BOB" && [[ "$u" == *disableaccountresult=admingroupunreadable* ]] && t "administrators group unreadable: Disable refused" ok || t "unreadable disable" no "$u"
u=$(post $CC lockaccount "$BOB"); ! locked "$BOB" && [[ "$u" == *lockaccountresult=admingroupunreadable* ]] && t "administrators group unreadable: Lock refused" ok || t "unreadable lock" no "$u"
curl -skL $R -c $CC -b $CC -o $O "$u"; grep -q 'id="protect-refused"' $O && grep -q 'Cannot check the administrators group' $O && t "the refusal is said on the account page" ok || t "unreadable shown" no
cat $W/cf > $CF; sleep 3; undisable bob
u=$(post $CC lockaccount "$A"); locked "$A" && [[ "$u" == *lockaccountresult=accountlocked* ]] && t "with bob active again, alice can be locked" ok || t "lock with two admins" no "$u"
undisable alice
tail -n 20 /var/log/service-desk/audit.log | grep -q '"lastadminforbidden"' && tail -n 20 /var/log/service-desk/audit.log | grep -q '"selfdisableforbidden"' && t "refusals in the audit log" ok || t "audit" no
echo "RESULT: $pass passed, $fail failed"
