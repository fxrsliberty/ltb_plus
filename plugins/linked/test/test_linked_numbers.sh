#!/bin/bash
# Linked accounts plugin, numbers on a directory like ENT: people block 1000000-1999999 but most people still carry
# old numbers below it (3001...), service accounts 3000000-3999999. A zone's twins (number + offset) must stay out
# of the block, the numbers people hold, the service block and other zones: +1000000 and +2000000 are refused, the
# page suggests 4000000. At creation a twin whose number is taken (or inside the block, e.g. a zone stored by an
# older version) is not made: reported, logged, the person stays without one. Run as root on the test machine.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; S="ou=entsim,$B"; PB="ou=users,$S"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
E=/usr/local/sbin/ltb-toolbox-linked; ZF=/var/lib/service-desk/linked-zones.json; CF=/etc/service-desk/config.inc.local.php
W=$(mktemp -d); chmod 700 $W; C=$W/c; O=$W/o; PA="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
SRC="cn=sysadmins,ou=groups,$S"
cp -p $CF $W/config.save; [ -f $ZF ] && cp -p $ZF $W/zones.save
cleanup(){ cp -p $W/config.save $CF; sleep 3; if [ -f $W/zones.save ]; then cp -p $W/zones.save $ZF; else rm -f $ZF; fi
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$S" 2>/dev/null
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
python3 - $CF $PB <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
add = "$create_uidnumber_min = 1000000;\n$create_uidnumber_max = 1999999;\n$create_service_uidnumber_min = 3000000;\n$create_service_uidnumber_max = 3999999;\n$linked_people_bases = array('%s');   # test_linked_numbers (put back after)\n" % sys.argv[2]
i = t.rfind("?>"); t = t[:i] + add + t[i:] if i >= 0 else t + "\n" + add
open(p, "w").write(t)
PY
sleep 3      # php-fpm caches PHP files for up to 2 seconds (opcache.revalidate_freq)
{
printf 'dn: %s\nobjectClass: organizationalUnit\nou: entsim\n\n' "$S"
for o in "$PB" "ou=groups,$S" "ou=other,$S"; do printf 'dn: %s\nobjectClass: organizationalUnit\nou: %s\n\n' "$o" "$(echo "${o%%,*}" | cut -d= -f2)"; done
for p in "e.one 3001" "e.two 3002" "e.three 3003" "e.new 1000500"; do set -- $p
  printf 'dn: uid=%s,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: %s\nuid: %s\nsn: Ent\nuidNumber: %s\ngidNumber: 2005\nhomeDirectory: /home/%s\n\n' $1 "$PB" $1 $1 $2 $1; done
printf 'dn: %s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: sysadmins\ngidNumber: 6012\n' "$SRC"
for p in e.one e.two e.three; do printf 'member: uid=%s,%s\nmemberUid: %s\n' $p "$PB" $p; done; echo
# something else already holds e.two's twin number (4003002)
printf 'dn: uid=squatter,ou=other,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: squatter\nuid: squatter\nsn: S\nuidNumber: 4003002\ngidNumber: 2005\nhomeDirectory: /home/squatter\n\n' "$S"
} | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
rm -f $ZF      # no other zones: the suggestion depends only on this directory's numbers

printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$PA")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$PA" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=linkedzones"
TOK=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
OFF=$(grep -oE 'id="lz_offset" name="uid_offset" type="number" min="1" value="[0-9]+"' $O | grep -oE '[0-9]+"$' | tr -d '"')
[ "$OFF" = 4000000 ] && t "suggested offset 4000000 (people 3001-1999999 + block; +2000000/+3000000 would hit the service block)" ok || t "suggestion" no "$OFF"
zp(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=linkedzones" --data-urlencode "token=$TOK" --data-urlencode "callerpw=$PA" --data-urlencode action=add --data-urlencode name=entdmz --data-urlencode suffix=.dmz --data-urlencode "source=$SRC" --data-urlencode place=default --data-urlencode "uid_offset=$1"; }
u=$(zp 1000000); [[ "$u" == *zoneresult=linkedzoneoffsetblock* ]] && t "+1000000 refused: twins 1003001... would sit in the people block" ok || t "+1000000" no "$u"
u=$(zp 2000000); [[ "$u" == *zoneresult=linkedzoneoffsetservice* ]] && t "+2000000 refused: twins up to 3999999 would reach the service-account block" ok || t "+2000000" no "$u"
u=$(zp 4000000); [[ "$u" == *zoneresult=linkedzoneadded* ]] && t "+4000000 accepted" ok || t "+4000000" no "$u"
ZB="ou=sysadmins,ou=groups,$S"
$Q -b "$ZB" "(uid=e.one.dmz)" uidNumber | grep -qx 'uidNumber: 4003001' && $Q -b "$ZB" "(uid=e.three.dmz)" uidNumber | grep -qx 'uidNumber: 4003003' && t "e.one / e.three get twins at 4003001 / 4003003" ok || t "twins" no
! $Q -b "$ZB" "(uid=e.two.dmz)" dn | grep -q ^dn: && t "e.two gets no twin: 4003002 is taken" ok || t "taken" no
out=$($E sync 2>&1); r=$?; [ $r = 1 ] && [[ "$out" == *"no linked account for e.two"*"taken by uid=squatter"* ]] && t "the sync reports it (exit 1) until it is fixed" ok || t "report" no "$r $out"
journalctl -t ltb-toolbox-linked --since "-10min" --no-pager 2>/dev/null | grep -q 'FAILED: no linked account for e.two' && t "logged (system log, tag ltb-toolbox-linked)" ok || t "logged" no

# a zone stored by an older version with an offset that lands inside the block: no twin, reported
python3 - $ZF "$SRC" "$S" <<'PY'
import json, sys
z = json.load(open(sys.argv[1]))
z.append({"name": "oldzone", "label": "OLD", "source": sys.argv[2], "suffix": ".old", "branch": "ou=old,ou=groups," + sys.argv[3],
          "group": "", "uid_offset": 997000, "rdn": "uid"})
json.dump(z, open(sys.argv[1], "w"), indent=4)
PY
printf 'dn: ou=old,ou=groups,%s\nobjectClass: organizationalUnit\nou: old\n' "$S" | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
out=$($E sync 2>&1); [[ "$out" == *"no linked account for e.one (e.one.old): uidNumber 1000001 is inside the people block"* ]] && ! $Q -b "ou=old,ou=groups,$S" "(uid=*.old)" dn | grep -q ^dn: && t "inside the people block (old zone): no twin, reported" ok || t "inside block" no "$out"

# the directory server's layout still fits: people 10001-19999, all inside the block -> +10000 accepted and suggested
r=$(cd /opt/ltb-toolbox/service-desk/htdocs && php -r 'require "../plugins/linked/lib.php"; $create_uidnumber_min = 10001; $create_uidnumber_max = 19999; $create_service_uidnumber_min = 0; echo linked_offset_problem(10000, array()) === "" ? "ok" : "no", " ", linked_next_offset(array());')
[ "$r" = "ok 10000" ] && t "the directory server's layout: +10000 accepted and suggested" ok || t "the directory server" no "$r"
echo "RESULT: $pass passed, $fail failed"
