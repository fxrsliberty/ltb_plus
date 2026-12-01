#!/bin/bash
# Linked accounts plugin: adopting twins made earlier, on a fixture shaped like the directory server's INT directory:
# people cn=<login>,ou=Users; source cn=sysadmins,ou=Groups; twins cn=<login>.dmz,ou=Users,ou=DMZ (cn = the login,
# uid=<login>.dmz, uidNumber = person + 10000, gidNumber 6100, home /home/<login>.dmz); mirror group
# cn=dmz-sysadmins,ou=Groups,ou=DMZ (groupOfNames + posixGroup 6100, placeholders cn=nobody,ou=DMZ and
# cn=nobody,ou=Users). People block 10001-19999 and the people branch ou=Users as on the directory server (set for the test, put
# back after).
# Adopting must lock nobody, create nobody and keep every membership; a new sysadmin then gets cn=<login>.dmz at
# person + 10000 with gid 6100; leaving sysadmins locks only that twin. Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; S="ou=intsim,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
E=/usr/local/sbin/ltb-toolbox-linked; ZF=/var/lib/service-desk/linked-zones.json; CF=/etc/service-desk/config.inc.local.php
W=$(mktemp -d); chmod 700 $W; C=$W/c; O=$W/o; PA="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
SRC="cn=sysadmins,ou=Groups,$S"; BR="ou=Users,ou=DMZ,$S"; MG="cn=dmz-sysadmins,ou=Groups,ou=DMZ,$S"
cp -p $CF $W/config.save
cleanup(){
  cp -p $W/config.save $CF; sleep 3
  [ -f $ZF ] && python3 - $ZF <<'PY'
import json, sys
z = [x for x in json.load(open(sys.argv[1])) if x.get("name") != "dmzsim"]
json.dump(z, open(sys.argv[1], "w"), indent=4)
PY
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$S" 2>/dev/null
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  rm -rf $W; }
trap cleanup EXIT
# the directory server's people block, for this test only
python3 - $CF <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
add = "$create_uidnumber_min = 10001;\n$create_uidnumber_max = 19999;   # test_linked_adopt (put back after)\n$linked_people_bases = array('ou=Users,ou=intsim,dc=example,dc=com');\n"
i = t.rfind("?>"); t = t[:i] + add + t[i:] if i >= 0 else t + "\n" + add
open(p, "w").write(t)
PY
sleep 3      # php-fpm caches PHP files for up to 2 seconds (opcache.revalidate_freq)

# the fixture
{
printf 'dn: %s\nobjectClass: organizationalUnit\nou: intsim\n\n' "$S"
for o in "ou=Users,$S" "ou=Groups,$S" "ou=DMZ,$S" "$BR" "ou=Groups,ou=DMZ,$S"; do printf 'dn: %s\nobjectClass: organizationalUnit\nou: %s\n\n' "$o" "$(echo "${o%%,*}" | cut -d= -f2)"; done
printf 'dn: cn=nobody,ou=Users,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
printf 'dn: cn=nobody,ou=DMZ,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
n=11; for p in pa.one pa.two pa.three pa.new; do
  printf 'dn: cn=%s,ou=Users,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: %s\nuid: %s\nsn: Sim%s\ngivenName: Pa\nuidNumber: 100%s\ngidNumber: 6012\nhomeDirectory: /home/%s\nloginShell: /bin/bash\n\n' $p "$S" $p $p $n $n $p
  n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: sysadmins\ngidNumber: 6012\nmember: cn=nobody,ou=Users,%s\n' "$SRC" "$S"
for p in pa.one pa.two pa.three; do printf 'member: cn=%s,ou=Users,%s\nmemberUid: %s\n' $p "$S" $p; done; echo
n=11; for p in pa.one pa.two pa.three; do
  printf 'dn: cn=%s.dmz,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\nobjectClass: shadowAccount\ncn: %s.dmz\nsn: Sim%s\nuid: %s.dmz\nuidNumber: 200%s\ngidNumber: 6100\nhomeDirectory: /home/%s.dmz\nloginShell: /bin/bash\n\n' $p "$BR" $p $n $p $n $p
  n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: dmz-sysadmins\ngidNumber: 6100\nmember: cn=nobody,ou=DMZ,%s\nmember: cn=nobody,ou=Users,%s\n' "$MG" "$S" "$S"
for p in pa.one pa.two pa.three; do printf 'member: cn=%s.dmz,%s\nmemberUid: %s.dmz\n' $p "$BR" $p; done; echo
} | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
snap(){ $Q -b "$S" "(|(uid=*.dmz)(cn=dmz-sysadmins))" uid cn sn uidNumber gidNumber homeDirectory pwdAccountLockedTime member memberUid | sort; }
snap > $W/before

# scripted rebuild without "adopt": shown, nothing changed
printf '[{"name":"dmzsim","label":"DMZ","source":"%s","suffix":".dmz","branch":"%s","group":"%s","uid_offset":10000}]' "$SRC" "$BR" "$MG" > $W/z.json
out=$($E import $W/z.json 2>&1); r=$?
[ $r != 0 ] && [[ "$out" == *linkedzoneadopt* ]] && [[ "$out" == *"3 account(s) of this zone already"* ]] && ! $E list | cut -f1 | grep -qx dmzsim && snap | cmp -s - $W/before && t "import without \"adopt\": the 3 existing twins shown, nothing changed" ok || t "import adopt" no "$r $out"
echo "$out" | grep -qE 'would: (create|lock|take|add)' && t "preview" no "$(echo "$out" | grep -E 'would: (create|lock|take|add)')" || t "preview: no account created or locked, no membership changed" ok

# the page: add the zone on the existing place -> preview, then confirm
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PA")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$PA" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones"
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
zp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode "callerpw=$PA" "$@"; }
u=$(zp --data-urlencode action=add --data-urlencode name=dmzsim --data-urlencode label=DMZ --data-urlencode suffix=.dmz --data-urlencode "source=$SRC" --data-urlencode place=other --data-urlencode "branch=$BR" --data-urlencode "group=$MG" --data-urlencode uid_offset=10000)
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones&zoneresult=linkedzoneadopt"
[[ "$u" == *zoneresult=linkedzoneadopt* ]] && grep -q 'id="zone-adopt"' $O && grep -q 'givenName - -&gt; Pa' $O && snap | cmp -s - $W/before && t "page: adoption shown first (names to follow: givenName), nothing changed yet" ok || t "page preview" no "$u | $(grep -c zone-adopt $O) $(grep -o 'givenName[^<]*' $O | head -2 | tr '\n' ' ') $(grep -o 'data-result="[a-z]*"' $O)"
u=$(zp --data-urlencode action=adopt); [[ "$u" == *zoneresult=linkedzoneadded* ]] && t "adoption confirmed" ok || t "adopt" no "$u"
snap > $W/after
diff <(grep -vE '^(givenName)' $W/before) <(grep -vE '^(givenName)' $W/after) >/dev/null && ! grep -q pwdAccountLockedTime $W/after && t "adopted: nobody locked or created; cn/uid/uidNumber/gidNumber/home and every membership (placeholders too) unchanged" ok || t "adopted unchanged" no "$(diff $W/before $W/after | head -5)"
python3 -c 'import json,sys;z=[x for x in json.load(open(sys.argv[1])) if x["name"]=="dmzsim"];print(z[0].get("rdn"))' $ZF | grep -qx cn && t "zone keeps rdn=cn (taken from the existing twins)" ok || t "rdn" no
[ "$($E sync | grep -c dmzsim)" = 0 ] && t "in step after the adoption (nightly sync changes nothing)" ok || t "in step" no "$($E sync)"

# names follow, the RDN (cn = the login) never
printf 'dn: cn=pa.one,ou=Users,%s\nchangetype: modify\nreplace: sn\nsn: Renamed\n' "$S" | $M >/dev/null; $E sync >/dev/null
a=$($Q -b "cn=pa.one.dmz,$BR" -s base cn sn); echo "$a" | grep -qx 'sn: Renamed' && echo "$a" | grep -qx 'cn: pa.one.dmz' && t "sn follows the person; cn (the RDN, the login) is never rewritten" ok || t "names" no "$a"

# a new sysadmin
printf 'dn: %s\nchangetype: modify\nadd: member\nmember: cn=pa.new,ou=Users,%s\n-\nadd: memberUid\nmemberUid: pa.new\n' "$SRC" "$S" | $M >/dev/null; $E sync >/dev/null
a=$($Q -b "cn=pa.new.dmz,$BR" -s base uid uidNumber gidNumber homeDirectory)
echo "$a" | grep -qx 'uid: pa.new.dmz' && echo "$a" | grep -qx 'uidNumber: 20014' && echo "$a" | grep -qx 'gidNumber: 6100' && echo "$a" | grep -qx 'homeDirectory: /home/pa.new.dmz' && \
  $Q -b "$MG" -s base member memberUid | grep -qi "member: cn=pa.new.dmz,$BR" && t "new sysadmin: cn=pa.new.dmz at person + 10000 (20014), gid 6100, in dmz-sysadmins" ok || t "new twin" no "$a"
! $Q -b "$BR" "(uid=pa.new.dmz)" dn | grep -q '^dn: uid=' && t "no uid= duplicate made" ok || t "duplicate" no

# leaving sysadmins locks only that twin
printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: cn=pa.new,ou=Users,%s\n-\ndelete: memberUid\nmemberUid: pa.new\n' "$SRC" "$S" | $M >/dev/null; $E sync >/dev/null
L=$($Q -b "$BR" "(pwdAccountLockedTime=*)" uid | sed -n 's/^uid: //p' | tr '\n' ' ')
[ "$L" = "pa.new.dmz " ] && ! $Q -b "$MG" -s base member | grep -qi "cn=pa.new.dmz" && [ "$($Q -b "$MG" -s base member | grep -c '^member:')" = 5 ] && t "pa.new left: only pa.new.dmz locked and out; 3 twins + 2 placeholders stay" ok || t "leaver" no "locked: $L"
echo "RESULT: $pass passed, $fail failed"
