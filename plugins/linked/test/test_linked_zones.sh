#!/bin/bash
# Linked accounts plugin, the workflow: Settings > Linked accounts (add a zone in its default place, refuse a
# duplicate, remove it = accounts closed, add it again = accounts open again), the account page, Create's
# branch list, the first-administrator hook (also as the web server), the nightly check's skip hook, and the
# numbers: offsets that would put twins inside the people block are refused, the people counter never moves.
# Needs the zones of test_linked.sh (adm, vpn) for the hook test; imports them when missing. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; AG="cn=admins,ou=groups,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
E=/usr/local/sbin/ltb-toolbox-linked; ZF=/var/lib/service-desk/linked-zones.json
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }; PA=$(gen); PB=$(gen)
W=$(mktemp -d); chmod 700 $W; C=$W/c; C2=$W/c2; O=$W/o
ZB="ou=admins,ou=groups,$B"; ZG="cn=admins.tst,$ZB"
setpw(){ printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $1 $B "$(slappasswd -s "$2")" | $M >/dev/null; }
cp -p $ZF $W/zones.save 2>/dev/null
cleanup(){
  $E remove tst >/dev/null 2>&1
  # test-only tidy-up: the zone's accounts, its group and container, the test administrator and its accounts
  for d in $($Q -b "$ZB" -s one "(uid=*.tst)" dn 2>/dev/null | sed -n 's/^dn: //p') "$ZG"; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done
  $Q -b "$ZB" -s one dn 2>/dev/null | grep -q ^dn: || ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$ZB" 2>/dev/null
  for g in "$AG" "cn=staff,ou=groups,$B"; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=zadmin,ou=users,%s\n' "$g" $B | $M >/dev/null 2>&1
    printf 'dn: %s\nchangetype: modify\ndelete: memberUid\nmemberUid: zadmin\n' "$g" | $M >/dev/null 2>&1; done
  $E sync >/dev/null 2>&1
  for d in $($Q -b $B "(|(uid=zadmin)(uid=zadmin.*))" dn 2>/dev/null | sed -n 's/^dn: //p'); do
    for g in $($Q -b $B "(member=$d)" dn | sed -n 's/^dn: //p'); do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$g" "$d" | $M >/dev/null 2>&1; done
    ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done
  [ -f $W/zones.save ] && python3 - $W/zones.save $ZF <<'PY'
import json, sys
keep = [z for z in json.load(open(sys.argv[2])) if z.get("name") != "tst"]
json.dump(keep, open(sys.argv[2], "w"), indent=4)
PY
  for u in alice bob; do printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $u $B | $M >/dev/null 2>&1; done
  /usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
$E import "$(dirname "$(readlink -f "$0")")/linked_zones.json" >/dev/null || { echo "RESULT: 0 passed, 1 failed (zones not imported)"; exit 1; }
setpw alice "$PA"; setpw bob "$PB"
login(){ printf 'httpd_username=%s&httpd_password=%s' $2 "$(printf %s "$3" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $1 -b $1 -o /dev/null --data-binary @- https://$H/sso/dologin; }
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
zp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode "callerpw=$PA" "$@"; }

# the page: administrators only, linked from Settings
login $C alice "$PA"; g "page=settings"
grep -q 'page=linkedzones' $O && t "Settings links to Linked accounts" ok || t "settings link" no
g "page=linkedzones"; grep -q 'id="linked-zone-add"' $O && grep -q 'data-zone="adm"' $O && t "administrator sees the zones page (adm listed)" ok || t "zones page" no
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
login $C2 bob "$PB"; curl -skL $R -c $C2 -b $C2 -o $W/o2 "https://$H/servicedesk/index.php?page=linkedzones"
! grep -q 'id="linked-zone-add"' $W/o2 && t "someone who is not an administrator does not get the zones page" ok || t "admin only" no

# numbers: offsets that would put twins inside the people block (or onto another zone's) are refused
CNT(){ $Q -b "cn=users,cn=numbering,$B" -s base uidNumber | sed -n 's/^uidNumber: //p'; }; C0=$(CNT)
u=$(zp --data-urlencode action=add --data-urlencode name=tsb --data-urlencode suffix=.tsb --data-urlencode "source=$AG" --data-urlencode place=default --data-urlencode uid_offset=10000)
[[ "$u" == *zoneresult=linkedzoneoffsetblock* ]] && t "offset 10000 refused: twins would be inside the people block 1000000-1999999" ok || t "offset in block" no "$u"
u=$(zp --data-urlencode action=add --data-urlencode name=tsb --data-urlencode suffix=.tsb --data-urlencode "source=$AG" --data-urlencode place=default --data-urlencode uid_offset=3500000)
[[ "$u" == *zoneresult=linkedzoneoffsetoverlap* ]] && t "offset 3500000 refused: twins would share numbers with zone adm (+3000000)" ok || t "offset overlap" no "$u"
printf '[{"name":"tsc","source":"%s","suffix":".tsc","uid_offset":20000}]' "$AG" > $W/bad.json
out=$($E import $W/bad.json 2>&1); r=$?; [ $r != 0 ] && [[ "$out" == *linkedzoneoffsetblock* ]] && ! $E list | cut -f1 | grep -qx tsc && t "import refuses the same (scripted rebuilds / --linked-accounts)" ok || t "import refusal" no "$r $out"
r=$(cd /opt/ltb-toolbox/service-desk/htdocs && php -r 'require "../plugins/linked/lib.php"; $create_uidnumber_min = 10001; $create_uidnumber_max = 19999; echo linked_offset_problem(10000, array()) === "" ? "ok" : "no", " ", linked_next_offset(array()), " ", linked_offset_problem(5000, array());')
[ "$r" = "ok 10000 linkedzoneoffsetblock" ] && t "the directory server's layout: people 10001-19999 + offset 10000 -> twins 20001-29999 accepted (suggested), 5000 refused" ok || t "the directory server example" no "$r"

# add a zone in its default place: next to the source group
AU=$($Q -b uid=alice,ou=users,$B -s base uidNumber | sed -n 's/^uidNumber: //p')
g "page=linkedzones"; OFF=$(grep -oE 'id="lz_offset" name="uid_offset" type="number" min="1" value="[0-9]+"' $O | grep -oE '[0-9]+"$' | tr -d '"')
u=$(zp --data-urlencode action=add --data-urlencode name=tst --data-urlencode label=TST --data-urlencode suffix=.tst --data-urlencode "source=$AG" --data-urlencode place=default --data-urlencode uid_offset=)
[[ "$u" == *zoneresult=linkedzoneadded* ]] && t "zone added from the page" ok || t "add" no "$u"
$Q -b "$ZB" -s base objectClass | grep -qi organizationalUnit && $Q -b "$ZG" -s base objectClass gidNumber | grep -qi posixGroup && t "default place: $ZB with $ZG (posix, numbered)" ok || t "place" no
a=$($Q -b "uid=alice.tst,$ZB" -s base uidNumber); echo "$a" | grep -q "uidNumber: $((AU+OFF))" && t "alice.tst made at once, number +$OFF (next free offset)" ok || t "twin" no "$a"
$Q -b "$ZG" -s base member memberUid | grep -q "memberUid: alice.tst" && t "alice.tst in the zone's group (member + memberUid)" ok || t "mirror" no
$E list | cut -f1 | grep -qx tst && t "zone kept in the zone list (engine sees it)" ok || t "list" no
[ "$(CNT)" = "$C0" ] && ! /usr/local/sbin/ltb-toolbox-check 2>&1 | grep -q 'counter users' && t "people counter unchanged ($C0), and the nightly check does not raise it for the twins" ok || t "counter" no "$C0 -> $(CNT) $(/usr/local/sbin/ltb-toolbox-check 2>&1 | grep counter)"
u=$(zp --data-urlencode action=add --data-urlencode name=tst --data-urlencode suffix=.tst2 --data-urlencode "source=$AG" --data-urlencode place=default)
[[ "$u" == *zoneresult=linkedzonenametaken* ]] && t "a second zone with the same name is refused" ok || t "duplicate" no "$u"
u=$(zp --data-urlencode action=add --data-urlencode name=tst2 --data-urlencode suffix=.tst --data-urlencode "source=$AG" --data-urlencode place=default)
[[ "$u" == *zoneresult=linkedzonesuffixtaken* ]] && t "the same ending in the same place is refused" ok || t "suffix" no "$u"
g "page=display&dn=uid%3Dalice%2Cou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"
grep -q 'id="linked-accounts"' $O && grep -q 'alice.tst' $O && t "account page shows alice.tst" ok || t "card" no
g "page=create"; ! grep -qi "ou=admins,ou=groups,dc=example,dc=com" $O && grep -qi "ou=users,dc=example,dc=com" $O && t "Create does not offer the zone's branch" ok || t "create branches" no

# remove: closed, nothing deleted; the nightly check leaves the closed accounts alone
u=$(zp --data-urlencode action=remove --data-urlencode name=tst); [[ "$u" == *zoneresult=linkedzoneremoved* ]] && t "zone removed from the page" ok || t "remove" no "$u"
$Q -b "uid=alice.tst,$ZB" -s base pwdAccountLockedTime | grep -q 000001010000Z && ! $Q -b "$ZG" -s base member | grep -qi "uid=alice.tst" && t "alice.tst closed and out of the group, still in the directory" ok || t "closed" no
! $E list | cut -f1 | grep -qx tst && $E branches | grep -qix "$ZB" && t "zone gone from the list; its branch still skipped by the check" ok || t "removed record" no
! /usr/local/sbin/ltb-toolbox-check 2>&1 | grep -q 'alice.tst' && t "nightly check reports nothing about the closed accounts" ok || t "check noise" no "$(/usr/local/sbin/ltb-toolbox-check 2>&1 | grep alice.tst | head -2)"
u=$(zp --data-urlencode action=add --data-urlencode name=tst --data-urlencode label=TST --data-urlencode suffix=.tst --data-urlencode "source=$AG" --data-urlencode place=default)
[[ "$u" == *zoneresult=linkedzoneadopt* ]] && $Q -b "uid=alice.tst,$ZB" -s base pwdAccountLockedTime | grep -q 000001010000Z && t "adding it again first shows what it would do to its closed accounts (nothing changed yet)" ok || t "re-add preview" no "$u"
u=$(zp --data-urlencode action=adopt)
! $Q -b "uid=alice.tst,$ZB" -s base pwdAccountLockedTime | grep -q pwdAccount && [[ "$u" == *linkedzoneadded* ]] && t "confirmed: the accounts open again" ok || t "re-add" no "$u"
$E remove tst >/dev/null

# first administrator: the hook brings the new administrator's accounts at once (root, and as the web server)
gen > $W/zpw
/usr/local/sbin/ltb-toolbox-admin --recover --name zadmin --password-file $W/zpw >/dev/null 2>&1
$Q -b "uid=zadmin.adm,ou=users,ou=adm,$B" -s base dn | grep -q ^dn: && $Q -b "cn=adm-admins,ou=groups,ou=adm,$B" -s base memberUid | grep -q "memberUid: zadmin.adm" && t "ltb-toolbox-admin: the new administrator's accounts made at once" ok || t "admin hook" no
printf 'dn: uid=zadmin.vpn,ou=users,ou=vpn,%s\nchangetype: delete\n' $B | $M >/dev/null 2>&1
printf 'zadmin\0%s' "$(cat $W/zpw)" | sudo -u www-data /usr/local/lib/ltb-toolbox/hooks/admin-added.d/linked "uid=zadmin,ou=users,$B" >/dev/null 2>&1
$Q -b "uid=zadmin.vpn,ou=users,ou=vpn,$B" -s base dn | grep -q ^dn: && t "the hook also works as the web server (setup page)" ok || t "www-data hook" no
grep -q 'hooks/admin-added.d' /var/www/ltb-toolbox/sso/setup.php 2>/dev/null || grep -rqs 'hooks/admin-added.d' /var/www/ltb-toolbox/ && t "the setup page runs the hooks" ok || t "setup page hooks" no
echo "RESULT: $pass passed, $fail failed"
