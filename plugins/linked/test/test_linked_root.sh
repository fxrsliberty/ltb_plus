#!/bin/bash
# Linked accounts plugin, q561 "root": on a directory whose rules give Service Desk's own account only READ in the
# zone's branch (INT: ou=DMZ), every change is made by the engine as root through its sudo rule. Fixture shaped like
# the directory server: cn=<login> people, cn=<login>.dmz twins at person + 10000, mirror cn=dmz-sysadmins gid 6100 with two
# placeholders, and copies of INT's rules {4} / {19} for ou=DMZ. Tests: Service Desk's account cannot write there;
# adoption on the page (preview, then Adopt) sets givenName, nothing locked; a new sysadmin gets a twin; the account
# card sets a twin's password (the twin signs in with it) and Unlock clears a failure lock; removing the zone closes
# the twins; a refused write or a missing engine leaves no zone recorded; the sudo rule allows only the page's
# commands. Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; S="ou=intacl,$B"; SD="cn=servicedesk,ou=services,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
E=/usr/local/sbin/ltb-toolbox-linked; ZF=/var/lib/service-desk/linked-zones.json; CF=/etc/service-desk/config.inc.local.php
K=$(dirname "$(readlink -f "$0")"); W=$(mktemp -d); chmod 700 $W; C=$W/c; O=$W/o
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }; PA=$(gen)
SRC="cn=sysadmins,ou=Groups,$S"; BR="ou=Users,ou=DMZ,$S"; MG="cn=dmz-sysadmins,ou=Groups,ou=DMZ,$S"; DB=$($Q -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p')
cp -p $CF $W/config.save; [ -f $ZF ] && cp -p $ZF $W/zones.save
acl_del(){ while :; do v=$($Q -b "$DB" -s base olcAccess | sed -n 's/^olcAccess: //p' | grep -F "$S" | head -1); [ -n "$v" ] || break
  printf 'dn: %s\nchangetype: modify\ndelete: olcAccess\nolcAccess: %s\n' "$DB" "$v" | $M >/dev/null || break; done; }
cleanup(){ [ -f $E.off ] && mv $E.off $E; acl_del; cp -p $W/config.save $CF; sleep 3
  if [ -f $W/zones.save ]; then cp -p $W/zones.save $ZF; else rm -f $ZF; fi
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$S" 2>/dev/null
  for u in alice bob; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done; rm -rf $W; }
trap cleanup EXIT
python3 - $CF <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
add = "$create_uidnumber_min = 10001;\n$create_uidnumber_max = 19999;\n$create_service_uidnumber_min = 30001;\n$create_service_uidnumber_max = 39999;\n$linked_people_bases = array('ou=Users,ou=intacl,dc=example,dc=com');   # test_linked_root (put back after)\n"
i = t.rfind("?>"); t = t[:i] + add + t[i:] if i >= 0 else t + "\n" + add
open(p, "w").write(t)
PY
sleep 3      # php-fpm caches PHP files for up to 2 seconds (opcache.revalidate_freq)
# the fixture (as root), then INT's rules for ou=DMZ and a branch where even root may only read (a refused write)
{
printf 'dn: %s\nobjectClass: organizationalUnit\nou: intacl\n\n' "$S"
for o in "ou=Users,$S" "ou=Groups,$S" "ou=DMZ,$S" "$BR" "ou=Groups,ou=DMZ,$S" "ou=Deny,$S" "ou=Users,ou=Deny,$S"; do printf 'dn: %s\nobjectClass: organizationalUnit\nou: %s\n\n' "$o" "$(echo "${o%%,*}" | cut -d= -f2)"; done
printf 'dn: cn=nobody,ou=Users,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
printf 'dn: cn=nobody,ou=DMZ,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
n=11; for p in pa.one pa.two pa.three pa.new; do
  printf 'dn: cn=%s,ou=Users,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: %s\nuid: %s\nsn: Sim%s\ngivenName: Pa\nuidNumber: 100%s\ngidNumber: 6012\nhomeDirectory: /home/%s\n\n' $p "$S" $p $p $n $n $p; n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: sysadmins\ngidNumber: 6012\nmember: cn=nobody,ou=Users,%s\nmember: uid=alice,ou=users,%s\nmemberUid: alice\n' "$SRC" "$S" "$B"
for p in pa.one pa.two pa.three; do printf 'member: cn=%s,ou=Users,%s\nmemberUid: %s\n' $p "$S" $p; done; echo
n=11; for p in pa.one pa.two pa.three; do
  printf 'dn: cn=%s.dmz,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\nobjectClass: shadowAccount\ncn: %s.dmz\nsn: Sim%s\nuid: %s.dmz\nuidNumber: 200%s\ngidNumber: 6100\nhomeDirectory: /home/%s.dmz\nloginShell: /bin/bash\n\n' $p "$BR" $p $n $p $n $p; n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: dmz-sysadmins\ngidNumber: 6100\nmember: cn=nobody,ou=DMZ,%s\nmember: cn=nobody,ou=Users,%s\n' "$MG" "$S" "$S"
for p in pa.one pa.two pa.three; do printf 'member: cn=%s.dmz,%s\nmemberUid: %s.dmz\n' $p "$BR" $p; done; echo
printf 'dn: cn=deny-sysadmins,ou=Deny,%s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: deny-sysadmins\ngidNumber: 6200\nmember: cn=nobody,ou=DMZ,%s\n\n' "$S" "$S"
} | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {4}to dn.subtree="ou=DMZ,%s" attrs=userPassword by self write by anonymous auth by * none\nolcAccess: {5}to dn.subtree="ou=DMZ,%s" by dn.exact="%s" read by self read by * none\n-\nadd: olcAccess\nolcAccess: {0}to dn.subtree="ou=Deny,%s" by * read\n' "$DB" "$S" "$S" "$SD" "$S" | $M >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (rules: $(cat $W/err))"; exit 1; }
printf 'dn: cn=pa.one.dmz,%s\nchangetype: modify\nreplace: description\ndescription: x\n' "$BR" | ldapmodify -x -H ldap://127.0.0.1 -D "$SD" -y $K/servicedesk.pw >$W/o 2>&1
grep -qi 'Insufficient access' $W/o && t "INT's rules in place: Service Desk's own account cannot write in ou=DMZ" ok || t "rules" no "$(cat $W/o)"
snap(){ $Q -b "$S" "(|(uid=*.dmz)(cn=dmz-sysadmins))" uid cn sn uidNumber gidNumber homeDirectory pwdAccountLockedTime member memberUid | sort; }
snap > $W/before

# the page
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PA")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$PA" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones"
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
zp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode "callerpw=$PA" "$@"; }
zadd(){ zp --data-urlencode action=add --data-urlencode "name=$1" --data-urlencode label=DMZ --data-urlencode suffix=.dmz --data-urlencode "source=$SRC" --data-urlencode place=other --data-urlencode "branch=$2" --data-urlencode "group=$3" --data-urlencode "uid_offset=${4:-10000}"; }
grep -q "lz_place_o').checked = true" $O && t "typing a DN selects 'Somewhere else'" ok || t "dn box" no

u=$(zadd dmzacl "$BR" "$MG")
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones&zoneresult=linkedzoneadopt"
[[ "$u" == *zoneresult=linkedzoneadopt* ]] && grep -q 'id="zone-adopt"' $O && grep -q 'would: create cn=alice.dmz' $O && snap | cmp -s - $W/before && t "adoption previewed (3 twins, givenName; alice.dmz to be made), nothing changed" ok || t "preview" no "$u"
u=$(zp --data-urlencode action=adopt)
[[ "$u" == *zoneresult=linkedzoneadded* ]] && t "Adopt: the engine made the changes (Service Desk's account could not)" ok || t "adopt" no "$u $(curl -skL $R -c $C -b $C "https://$H/servicedesk/index.php?page=linkedzones&zoneresult=x" | grep -o 'FAILED[^<]*' | head -2)"
for p in pa.one pa.two pa.three; do $Q -b "cn=$p.dmz,$BR" -s base givenName | grep -qx 'givenName: Pa' || g=no; done
[ "${g:-ok}" = ok ] && ! $Q -b "$BR" "(pwdAccountLockedTime=*)" dn | grep -q ^dn: && $Q -b "cn=alice.dmz,$BR" -s base gidNumber | grep -qx 'gidNumber: 6100' && t "givenName set on the 3 twins, alice.dmz made (cn=, gid 6100), nobody locked" ok || t "adopted" no
printf 'dn: %s\nchangetype: modify\nadd: member\nmember: cn=pa.new,ou=Users,%s\n-\nadd: memberUid\nmemberUid: pa.new\n' "$SRC" "$S" | $M >/dev/null
u=$(zp --data-urlencode action=sync); a=$($Q -b "cn=pa.new.dmz,$BR" -s base uidNumber gidNumber)
[[ "$u" == *zoneresult=linkedzonesynced* ]] && echo "$a" | grep -qx 'uidNumber: 20014' && echo "$a" | grep -qx 'gidNumber: 6100' && t "a new sysadmin: 'Bring in step now' makes cn=pa.new.dmz at 20014, gid 6100" ok || t "new twin" no "$u $a"

# account card: own twin password; Unlock
g2(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=display&dn=uid%3Dalice%2Cou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"; }
g2; grep -q 'alice.dmz' $O && t "account card lists alice.dmz" ok || t "card" no
lp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedaccount" --data-urlencode "dn=uid=alice,ou=users,$B" --data-urlencode zone=dmzacl --data-urlencode "token=$TOK" --data-urlencode "mainpw=${MAINPW-$PA}" --data-urlencode "callerpw=$PA" "$@"; }
PT=$(gen); u=$(lp --data-urlencode action=setpassword --data-urlencode "password=$PT" --data-urlencode "password2=$PT")
[[ "$u" == *linkedpasswordset* ]] && ldapwhoami -x -H ldap://127.0.0.1 -D "cn=alice.dmz,$BR" -y <(printf %s "$PT") >/dev/null 2>&1 && t "own twin password set through the engine; alice.dmz signs in with it" ok || t "setpw" no "$u"
g2; grep -q 'Its own password, different from your main one.' $O && t "account card: alice.dmz 'has a password' (pwdChangedTime; userPassword is not readable there)" ok || t "has password" no
u=$(lp --data-urlencode action=setpassword --data-urlencode "password=$PA" --data-urlencode "password2=$PA"); [[ "$u" == *linkedpasswordsame* ]] && t "the main password is refused" ok || t "same" no "$u"
u=$(lp --data-urlencode action=setpassword --data-urlencode "password=short1A" --data-urlencode "password2=short1A"); [[ "$u" == *linkedpasswordrefused* ]] && t "a weak password is refused" ok || t "weak" no "$u"
printf 'dn: cn=alice.dmz,%s\nchangetype: modify\nreplace: pwdAccountLockedTime\npwdAccountLockedTime: 20261130120000Z\n' "$BR" | $M >/dev/null
u=$(lp --data-urlencode action=unlock); [[ "$u" == *linkedunlocked* ]] && ! $Q -b "cn=alice.dmz,$BR" -s base pwdAccountLockedTime | grep -q pwdAccount && t "Unlock clears a failure lock through the engine" ok || t "unlock" no "$u"

# failures leave no zone recorded
u=$(zadd denyz "ou=Users,ou=Deny,$S" "cn=deny-sysadmins,ou=Deny,$S" 30000)
[[ "$u" == *zoneresult=linkedzonefailed* ]] && ! $E list | cut -f1 | grep -qx denyz && t "a refused write: zone not recorded (rolled back), page says so" ok || t "rollback" no "$u"
mv $E $E.off; u=$(zadd nozone "ou=Users,ou=Deny,$S" "cn=deny-sysadmins,ou=Deny,$S" 30000); mv $E.off $E
[[ "$u" == *zoneresult=linkedengine* ]] && ! $E list | cut -f1 | grep -qx nozone && t "engine missing: nothing recorded, page says so" ok || t "no engine" no "$u"

# the sudo rule: only the page's commands
l=$(sudo -l -U www-data 2>/dev/null)
echo "$l" | grep -q 'ltb-toolbox-linked setpw \*' && echo "$l" | grep -q 'ltb-toolbox-linked add --adopt' && ! echo "$l" | grep -qE 'ltb-toolbox-linked (import|forget|remove-all|list|branches)' && t "sudo -l -U www-data: only same / sync / add / remove / setpw / unlock" ok || t "sudo list" no
sudo -u www-data sudo -n $E import $K/linked_zones.json >/dev/null 2>&1; r1=$?
sudo -u www-data sudo -n $E forget "uid=alice,ou=users,$B" >/dev/null 2>&1; r2=$?
o=$(sudo -u www-data sudo -n $E setpw 'bad;zone' x </dev/null 2>&1); r3=$?
o4=$(sudo -u www-data sudo -n $E setpw dmzacl nobody.here </dev/null 2>&1)
[ $r1 != 0 ] && [ $r2 != 0 ] && [ $r3 = 2 ] && [[ "$o" == *linkedbadrequest* ]] && [[ "$o4" == *linkednotfound* ]] && t "import / forget refused by sudo; bad arguments and unknown twins refused by the engine" ok || t "sudo refusals" no "$r1 $r2 $r3 $o $o4"

# q562 harden: the engine checks who is asking (the web server alone can change nothing that opens access)
EW(){ sudo -u www-data sudo -n $E "$@" 2>&1; }
PB=$(gen); printf 'dn: uid=bob,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PB")" | $M >/dev/null
N1=$(gen)
r=$(printf 'wrong-password\0%s' "$N1" | EW setpw dmzacl alice.dmz); [[ "$r" == *linkedmainwrong* ]] && ! ldapwhoami -x -H ldap://127.0.0.1 -D "cn=alice.dmz,$BR" -y <(printf %s "$N1") >/dev/null 2>&1 && t "setpw with a wrong current password: refused, nothing set" ok || t "wrong main" no "$r"
r=$(printf '\0%s' "$N1" | EW setpw dmzacl alice.dmz); [[ "$r" == *linkedpasswordfailed* || "$r" == *linkedmainwrong* ]] && t "setpw without the current password: refused" ok || t "missing main" no "$r"
r=$(printf '%s\0%s' "$PA" "$N1" | EW setpw dmzacl pa.one.dmz); [[ "$r" == *linkedmainwrong* ]] && t "someone else's twin with your own password: refused" ok || t "other twin" no "$r"
journalctl -t ltb-toolbox-linked --since "-5min" --no-pager 2>/dev/null | grep -q 'refused setpw for pa.one.dmz' && ! journalctl -t ltb-toolbox-linked --since "-5min" --no-pager | grep -qF "$PA" && t "refusals logged (tag ltb-toolbox-linked), no password in the log" ok || t "log" no
u=$(MAINPW=$PA lp --data-urlencode action=setpassword --data-urlencode "password=Qwerty123456!" --data-urlencode "password2=Qwerty123456!"); [[ "$u" == *linkedpasswordrefused* ]] && t "a pattern password (Qwerty123456!) is refused by the directory's rules (cracklib)" ok || t "dictionary" no "$u"
u=$(MAINPW=wrong-password lp --data-urlencode action=setpassword --data-urlencode "password=$N1" --data-urlencode "password2=$N1"); [[ "$u" == *linkedmainwrong* ]] && t "the account card refuses a wrong current password" ok || t "card wrong main" no "$u"
printf 'dn: cn=alice.dmz,%s\nchangetype: modify\nreplace: pwdAccountLockedTime\npwdAccountLockedTime: 20261130120000Z\n' "$BR" | $M >/dev/null
r=$(printf 'bob\0%s' "$PB" | EW unlock dmzacl alice.dmz); [[ "$r" == *linkedauthfailed* ]] && $Q -b "cn=alice.dmz,$BR" -s base pwdAccountLockedTime | grep -q pwdAccount && t "unlock by someone who is not an operator: refused" ok || t "unlock non-operator" no "$r"
OG="cn=operators,ou=groups,$B"; printf 'dn: %s\nchangetype: modify\nadd: member\nmember: uid=bob,ou=users,%s\n' "$OG" $B | $M >/dev/null
r=$(printf 'bob\0%s' "$PB" | EW unlock dmzacl alice.dmz); [[ "$r" == *linkedunlocked* ]] && t "unlock by an operator: done" ok || t "unlock operator" no "$r"
r2=$(printf 'bob\0%s' "$PB" | EW sync dmzacl); r3=$(printf 'bob\0%s\0{"name":"bobz","source":"%s","suffix":".bob"}' "$PB" "$SRC" | EW add); r4=$(printf 'alice\0wrong-password' | EW remove dmzacl)
printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=bob,ou=users,%s\n' "$OG" $B | $M >/dev/null
[[ "$r2" == *linkedauthfailed* && "$r3" == *linkedauthfailed* && "$r4" == *linkedauthfailed* ]] && ! $E list | cut -f1 | grep -qx bobz && $E list | cut -f1 | grep -qx dmzacl && t "sync / add / remove need an administrator's own password (an operator, a wrong password: refused)" ok || t "admin only" no "$r2 | $r3 | $r4"
printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: cn=pa.new,ou=Users,%s\n' "$SRC" "$S" | $M >/dev/null
EW sync dmzacl </dev/null >/dev/null; $Q -b "cn=pa.new.dmz,$BR" -s base pwdAccountLockedTime | grep -q 000001010000Z && t "without credentials the web server may only close (pa.new left: closed at once)" ok || t "close only" no
printf 'dn: %s\nchangetype: modify\nadd: member\nmember: cn=pa.new,ou=Users,%s\n' "$SRC" "$S" | $M >/dev/null
EW sync dmzacl </dev/null >/dev/null; $Q -b "cn=pa.new.dmz,$BR" -s base pwdAccountLockedTime | grep -q 000001010000Z && t "... and may not reopen (pa.new back: still closed)" ok || t "no reopen" no
systemctl start ltb-toolbox-linked.service; ! $Q -b "cn=pa.new.dmz,$BR" -s base pwdAccountLockedTime | grep -q pwdAccount && t "the nightly root run (ltb-toolbox-linked.service) reopens it" ok || t "nightly" no

# remove the zone: twins closed
u=$(zp --data-urlencode action=remove --data-urlencode name=dmzacl)
[[ "$u" == *zoneresult=linkedzoneremoved* ]] && [ "$($Q -b "$BR" "(pwdAccountLockedTime=000001010000Z)" dn | grep -c ^dn:)" = 5 ] && [ "$($Q -b "$MG" -s base member | grep -c '^member:')" = 2 ] && t "zone removed: the 5 twins closed, only the 2 placeholders stay in dmz-sysadmins" ok || t "remove" no "$u"
echo "RESULT: $pass passed, $fail failed"
