#!/bin/bash
# Linked accounts plugin, q564 "scripted": the directory server's DMZ adoption as part of the install, on a fixture shaped like INT
# (cn=<login> people and twins at person + 10000, mirror cn=dmz-sysadmins gid 6100 with two placeholders, INT's rules:
# Service Desk's account read-only in ou=DMZ). (a) the dry run's preview from the kit's engine + library copied to a
# temporary folder (no Service Desk configuration, nothing installed) shows the would-lines and changes nothing;
# (c) a wrong source group (one member): the preview warns, the real run refuses, nothing locked; the page shows the
# warning loudly; (b) the real run (the installer's plugin step with --linked-accounts) adopts: givenName set, nobody
# locked, a twin made for a new source member; (d) an upgrade re-run without answers keeps the zone and is in step.
# Also the form's choices (no defaults; typed place with "Next to the group" refused). Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; S="ou=intins,$B"; SD="cn=servicedesk,ou=services,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
E=/usr/local/sbin/ltb-toolbox-linked; ZF=/var/lib/service-desk/linked-zones.json; CF=/etc/service-desk/config.inc.local.php
K=$(dirname "$(readlink -f "$0")"); W=$(mktemp -d); chmod 700 $W; C=$W/c; O=$W/o
gen(){ echo "$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; }; PA=$(gen)
SRC="cn=sysadmins,ou=Groups,$S"; ONE="cn=onlyone,ou=Groups,$S"; BR="ou=Users,ou=DMZ,$S"; MG="cn=dmz-sysadmins,ou=Groups,ou=DMZ,$S"
DB=$($Q -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p')
cp -p $CF $W/config.save; [ -f $ZF ] && cp -p $ZF $W/zones.save
override(){ python3 - $CF <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
add = "$create_uidnumber_min = 10001;\n$create_uidnumber_max = 19999;\n$create_service_uidnumber_min = 30001;\n$create_service_uidnumber_max = 39999;\n$linked_people_bases = array('ou=Users,ou=intins,dc=example,dc=com');   # test_linked_install (put back after)\n"
i = t.rfind("?>"); t = t[:i] + add + t[i:] if i >= 0 else t + "\n" + add
open(p, "w").write(t)
PY
sleep 3; }
acl_del(){ while :; do v=$($Q -b "$DB" -s base olcAccess | sed -n 's/^olcAccess: //p' | grep -F "$S" | head -1); [ -n "$v" ] || break
  printf 'dn: %s\nchangetype: modify\ndelete: olcAccess\nolcAccess: %s\n' "$DB" "$v" | $M >/dev/null || break; done; }
cleanup(){ [ -n "${SAVE_PREVIEW:-}" ] && cp $W/preview_right $W/preview_wrong $W/real_right "$SAVE_PREVIEW"/ 2>/dev/null; acl_del; cp -p $W/config.save $CF; sleep 3
  if [ -f $W/zones.save ]; then cp -p $W/zones.save $ZF; else rm -f $ZF; fi
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$S" 2>/dev/null
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
override
{
printf 'dn: %s\nobjectClass: organizationalUnit\nou: intins\n\n' "$S"
for o in "ou=Users,$S" "ou=Groups,$S" "ou=DMZ,$S" "$BR" "ou=Groups,ou=DMZ,$S"; do printf 'dn: %s\nobjectClass: organizationalUnit\nou: %s\n\n' "$o" "$(echo "${o%%,*}" | cut -d= -f2)"; done
printf 'dn: cn=nobody,ou=Users,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
printf 'dn: cn=nobody,ou=DMZ,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' "$S"
n=11; for p in pa.one pa.two pa.three pa.new; do
  printf 'dn: cn=%s,ou=Users,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: %s\nuid: %s\nsn: Sim%s\ngivenName: Pa\nuidNumber: 100%s\ngidNumber: 6012\nhomeDirectory: /home/%s\n\n' $p "$S" $p $p $n $n $p; n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: sysadmins\ngidNumber: 6012\nmember: cn=nobody,ou=Users,%s\n' "$SRC" "$S"
for p in pa.one pa.two pa.three pa.new; do printf 'member: cn=%s,ou=Users,%s\nmemberUid: %s\n' $p "$S" $p; done; echo
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: onlyone\ngidNumber: 6050\nmember: cn=pa.one,ou=Users,%s\nmemberUid: pa.one\n\n' "$ONE" "$S"
n=11; for p in pa.one pa.two pa.three; do
  printf 'dn: cn=%s.dmz,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\nobjectClass: shadowAccount\ncn: %s.dmz\nsn: Sim%s\nuid: %s.dmz\nuidNumber: 200%s\ngidNumber: 6100\nhomeDirectory: /home/%s.dmz\nloginShell: /bin/bash\n\n' $p "$BR" $p $n $p $n $p; n=$((n+1)); done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: dmz-sysadmins\ngidNumber: 6100\nmember: cn=nobody,ou=DMZ,%s\nmember: cn=nobody,ou=Users,%s\n' "$MG" "$S" "$S"
for p in pa.one pa.two pa.three; do printf 'member: cn=%s.dmz,%s\nmemberUid: %s.dmz\n' $p "$BR" $p; done; echo
} | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {4}to dn.subtree="ou=DMZ,%s" attrs=userPassword by self write by anonymous auth by * none\nolcAccess: {5}to dn.subtree="ou=DMZ,%s" by dn.exact="%s" read by self read by * none\n' "$DB" "$S" "$S" "$SD" | $M >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (rules: $(cat $W/err))"; exit 1; }
snap(){ $Q -b "$S" "(|(uid=*.dmz)(cn=dmz-sysadmins))" uid cn sn givenName uidNumber gidNumber homeDirectory pwdAccountLockedTime member memberUid | sort; }
snap > $W/before
snap3(){ for p in pa.one pa.two pa.three; do $Q -b "cn=$p.dmz,$BR" -s base cn uid uidNumber gidNumber homeDirectory loginShell; done; }
snap3 > $W/three
zone(){ printf '{"name":"%s","label":"DMZ","source":"%s","suffix":".dmz","branch":"%s","group":"%s","uid_offset":10000,"rdn":"cn","adopt":true}' "$1" "$2" "$BR" "$MG"; }
printf '[%s]' "$(zone dmzins "$SRC")" > $W/right.json; printf '[%s]' "$(zone wrongz "$ONE")" > $W/wrong.json

# (a) the dry run's preview: kit files in a temporary folder, no Service Desk configuration, nothing installed
P=$W/pv; mkdir -p $P/sd/plugins/linked; cp $K/plugins/linked/ltb-toolbox-linked $P/; cp $K/sd-fork/plugins/linked/lib.php $P/sd/plugins/linked/
req(){ printf '{"zones":%s,"uid_range":"10001-19999","svc_range":"30001-39999","disabled_group":"cn=disabled-accounts,ou=groups,%s"}' "$(cat $1)" $B; }
o=$(req $W/right.json | LTB_SD_ROOT=$P/sd php $P/ltb-toolbox-linked preview - 2>&1); echo "$o" > $W/preview_right
echo "$o" | grep -q '^zone dmzins: adopt 3 existing account(s) in ou=Users,ou=DMZ,ou=intins,dc=example,dc=com; would create 1, lock 0' && echo "$o" | grep -q 'would: set names of pa.one.dmz: givenName - -> Pa' && echo "$o" | grep -q "would: create cn=pa.new.dmz,$BR (uidNumber 20014, gidNumber 6100)" && ! echo "$o" | grep -q WARNING && snap | cmp -s - $W/before && t "(a) dry-run preview from the kit alone: adopt 3, givenName, create pa.new.dmz (20014, gid 6100), lock 0; nothing changed" ok || t "(a) preview" no "$o"
o=$(req $W/wrong.json | LTB_SD_ROOT=$P/sd php $P/ltb-toolbox-linked preview - 2>&1); echo "$o" > $W/preview_wrong
echo "$o" | grep -q 'lock 2' && echo "$o" | grep -q 'WARNING: adopting would LOCK 2 of the 3 existing account(s).*MORE THAN HALF' && echo "$o" | grep -q 'WARNING: the real run REFUSES this zone' && snap | cmp -s - $W/before && t "(c) wrong source group: the preview warns (lock 2 of 3, the real run refuses)" ok || t "(c) preview" no "$o"
# (c) the real run refuses it
o=$(bash $K/plugins/linked/install.sh --linked-accounts $W/wrong.json 2>&1); echo "$o" > $W/real_wrong
[[ "$o" == *linkedzonelockmany* ]] && [[ "$o" == *"refused: adopting zone wrongz would lock 2 of 3"* ]] && ! $E list | cut -f1 | grep -qx wrongz && snap | cmp -s - $W/before && t "(c) real run: zone refused, not recorded, nobody locked" ok || t "(c) real" no "$(echo "$o" | tail -4)"

# the page: choices without defaults; typed place + 'Next to the group' refused; the loud warning on a bad adoption
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PA")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$PA" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones"
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
grep -q '<option value="" selected disabled>' $O && ! grep -q 'id="lz_place_d" value="default" checked' $O && t "form: 'Members of' and the place have no default" ok || t "form defaults" no
zp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode "callerpw=$PA" --data-urlencode action=add --data-urlencode name=pgz --data-urlencode suffix=.dmz --data-urlencode uid_offset=10000 "$@"; }
u1=$(zp --data-urlencode place=default); u2=$(zp --data-urlencode "source=$SRC"); u3=$(zp --data-urlencode "source=$SRC" --data-urlencode place=default --data-urlencode "branch=$BR")
[[ "$u1" == *linkedzonenosourcechosen* && "$u2" == *zoneresult=linkedzoneplace* && "$u3" == *linkedzoneplaceconflict* ]] && t "form: no group / no place / typed place with 'Next to the group' -- each refused with its message" ok || t "form refusals" no "$u1 | $u2 | $u3"
u=$(zp --data-urlencode "source=$ONE" --data-urlencode place=other --data-urlencode "branch=$BR" --data-urlencode "group=$MG")
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones&zoneresult=linkedzoneadopt"
[[ "$u" == *linkedzoneadopt* ]] && grep -q 'class="text-danger fw-bold zone-warning">WARNING: adopting would LOCK 2 of the 3' $O && snap | cmp -s - $W/before && t "page: the adoption preview shows the lock warning loudly (nothing changed)" ok || t "page warning" no "$u"

# (b) the real run adopts (the installer's plugin step with --linked-accounts, as root)
o=$(bash $K/plugins/linked/install.sh --linked-accounts $W/right.json 2>&1); echo "$o" > $W/real_right
[[ "$o" == *"zone dmzins: adopting 3 existing account(s)"*"preview:"* ]] && [[ "$o" == *"zone dmzins: added (linkedzoneadded)"* ]] && t "(b) real run: preview shown, then applied (in the installer's report)" ok || t "(b) real" no "$(echo "$o" | tail -5)"
g=ok; for p in pa.one pa.two pa.three; do $Q -b "cn=$p.dmz,$BR" -s base givenName uidNumber | grep -qx 'givenName: Pa' || g=no; done
a=$($Q -b "cn=pa.new.dmz,$BR" -s base uidNumber gidNumber)
[ $g = ok ] && echo "$a" | grep -qx 'uidNumber: 20014' && echo "$a" | grep -qx 'gidNumber: 6100' && ! $Q -b "$BR" "(pwdAccountLockedTime=*)" dn | grep -q ^dn: && [ "$($Q -b "$MG" -s base member | grep -c '^member:')" = 6 ] && t "(b) givenName on the 3 twins, cn=pa.new.dmz made (20014, gid 6100), nobody locked, 4 twins + 2 placeholders in the group" ok || t "(b) result" no "$a"
snap3 | cmp -s - $W/three && t "(b) the 3 existing twins: cn / uid / numbers / home / shell unchanged" ok || t "(b) unchanged" no "$(snap3 | diff $W/three - | head -4)"

# (d) an upgrade re-run without answers keeps the zone and is in step
B2=dc=example,dc=com; bash $K/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B2 --bind-pw-file $K/servicedesk.pw --admin-group cn=admins,ou=groups,$B2 --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common </dev/null > $W/inst.log 2>&1; r=$?
override
s=$($E sync 2>&1)
[ $r = 0 ] && $E list | cut -f1 | grep -qx dmzins && ! echo "$s" | grep -q '^dmzins:' && t "(d) upgrade re-run without answers: zone kept, in step" ok || t "(d) upgrade" no "rc=$r $(echo "$s" | grep dmzins | head -3)"
echo "RESULT: $pass passed, $fail failed"
