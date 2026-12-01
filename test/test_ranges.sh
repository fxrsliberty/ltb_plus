#!/bin/bash
# Number blocks as installer options (--uid-range / --gid-range / --svc-range), like a first install on the directory server:
# 36 people at 10001-10036, groups at 6004-6100, no counters yet -> install with 10001-19999 / 6001-6999 /
# 30001-39999 -> counters start above the highest number in each block (next person 10037), nothing renumbered,
# kept in toolbox.conf and Service Desk's settings; a re-run without the options keeps them. With the linked
# accounts plugin: a DMZ zone at +10000 is accepted. Puts the default blocks and the counters back. Run as root.
set -u
B=dc=example,dc=com; S="ou=rangesim,$B"; K=$(dirname "$(readlink -f "$0")"); NB="cn=numbering,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W; CF=/etc/service-desk/config.inc.local.php
inst(){ bash $K/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file $K/servicedesk.pw --admin-group cn=admins,ou=groups,$B --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common "$@" </dev/null > $W/inst.log 2>&1; }
cval(){ $Q -b "cn=$1,$NB" -s base $2 | sed -n "s/^$2: //p"; }
for c in "users uidNumber" "groups gidNumber" "services uidNumber"; do set -- $c; echo "$1 $2 $(cval $1 $2)" >> $W/counters; done
cleanup(){
  for g in "cn=admins,ou=groups,$B" "cn=staff,ou=groups,$B"; do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: uid=zrange,ou=users,%s\n' "$g" $B | $M >/dev/null 2>&1
    printf 'dn: %s\nchangetype: modify\ndelete: memberUid\nmemberUid: zrange\n' "$g" | $M >/dev/null 2>&1; done
  [ -x /usr/local/sbin/ltb-toolbox-linked ] && /usr/local/sbin/ltb-toolbox-linked sync >/dev/null 2>&1
  for d in $($Q -b $B "(|(uid=zrange)(uid=zrange.*))" dn | sed -n 's/^dn: //p'); do
    for g in $($Q -b $B "(member=$d)" dn | sed -n 's/^dn: //p'); do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$g" "$d" | $M >/dev/null 2>&1; done
    ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$S" 2>/dev/null
  inst --uid-range 1000000-1999999 --gid-range 2000000-2999999 --svc-range 3000000-3999999
  while read -r n a v; do printf 'dn: cn=%s,%s\nchangetype: modify\nreplace: %s\n%s: %s\n' $n $NB $a $a $v | $M >/dev/null; done < $W/counters
  rm -rf $W; }
trap cleanup EXIT
{
printf 'dn: %s\nobjectClass: organizationalUnit\nou: rangesim\n\n' "$S"
printf 'dn: ou=Users,%s\nobjectClass: organizationalUnit\nou: Users\n\n' "$S"
for i in $(seq 1 36); do n=$((10000+i)); printf 'dn: cn=r%02d,ou=Users,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: r%02d\nuid: r%02d\nsn: R\nuidNumber: %s\ngidNumber: 2005\nhomeDirectory: /home/r%02d\n\n' $i "$S" $i $i $n $i; done
for g in "noc 6004" "sysadmins 6012" "proxmox-admins 6022" "dmz-sysadmins 6100"; do set -- $g; printf 'dn: cn=%s,%s\nobjectClass: groupOfMembers\nobjectClass: posixGroup\ncn: %s\ngidNumber: %s\n\n' $1 "$S" $1 $2; done
} | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
# no counters yet (as on the directory server)
for c in users groups services; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=$c,$NB" 2>/dev/null; done
before=$($Q -b "$S" "(|(uidNumber=*)(gidNumber=*))" uidNumber gidNumber | sort | md5sum)

inst --uid-range 10001-19999 --gid-range 6001-6999 --svc-range 30001-39999; r=$?
[ $r = 0 ] && grep -q 'number blocks: people 10001-19999, groups 6001-6999, service accounts 30001-39999' $W/inst.log && t "install with the ranges (reported)" ok || t "install" no "rc=$r $(tail -3 $W/inst.log)"
[ "$(cval users uidNumber)" = 10036 ] && [ "$(cval groups gidNumber)" = 6100 ] && [ "$(cval services uidNumber)" = 30000 ] && t "counters start above the highest number in each block (10036, 6100; services empty: 30000)" ok || t "counters" no "$(cval users uidNumber) $(cval groups gidNumber) $(cval services uidNumber)"
[ "$($Q -b "$S" "(|(uidNumber=*)(gidNumber=*))" uidNumber gidNumber | sort | md5sum)" = "$before" ] && t "nothing renumbered" ok || t "renumbered" no
c=$(grep -E '^(UID|GID|SVC)_(MIN|MAX)=' /etc/ltb-toolbox/toolbox.conf | tr '\n' ' ')
[ "$c" = "UID_MIN=10001 UID_MAX=19999 GID_MIN=6001 GID_MAX=6999 SVC_MIN=30001 SVC_MAX=39999 " ] && grep -q '^\$create_uidnumber_min = 10001;' $CF && grep -q '^\$create_service_uidnumber_max = 39999;' $CF && grep -q '^\$create_group_gidnumber_min = 6001;' $CF && t "kept in toolbox.conf and Service Desk's settings" ok || t "recorded" no "$c"
head -c 18 /dev/urandom | base64 | tr -d '/+=' | sed 's/$/Aa1!/' | tr -d '\n' > $W/pw
/usr/local/sbin/ltb-toolbox-admin --recover --name zrange --password-file $W/pw >/dev/null 2>&1
[ "$($Q -b "uid=zrange,ou=users,$B" -s base uidNumber | sed -n 's/^uidNumber: //p')" = 10037 ] && t "next person gets 10037" ok || t "next person" no "$($Q -b "uid=zrange,ou=users,$B" -s base uidNumber)"
inst; r=$?
c2=$(grep -E '^(UID|GID|SVC)_(MIN|MAX)=' /etc/ltb-toolbox/toolbox.conf | tr '\n' ' ')
[ $r = 0 ] && [ "$c2" = "$c" ] && [ "$(cval users uidNumber)" = 10037 ] && t "a re-run without the options keeps the blocks and the counters" ok || t "re-run" no "rc=$r $c2 $(cval users uidNumber)"
inst --uid-range 1-5; [ $? != 0 ] && grep -q 'MIN-MAX with 1000' $W/inst.log && t "a range below 1000 is refused" ok || t "bad range" no
inst --uid-range 10001-19999 --svc-range 15000-39999; [ $? != 0 ] && grep -q 'overlap' $W/inst.log && t "people and service blocks may not overlap" ok || t "overlap" no
if [ -f /opt/ltb-toolbox/service-desk/plugins/linked/lib.php ]; then
  r=$(cd /opt/ltb-toolbox/service-desk/htdocs && php -r 'require "../conf/config.inc.php"; $linked_people_bases = array("ou=Users,ou=rangesim,dc=example,dc=com"); require "../plugins/linked/lib.php"; $l = ldap_connect($ldap_url); ldap_set_option($l, LDAP_OPT_PROTOCOL_VERSION, 3); ldap_bind($l, $ldap_binddn, $ldap_bindpw); echo linked_offset_problem(10000, array(), $l) === "" ? "ok" : linked_offset_problem(10000, array(), $l), " ", linked_next_offset(array(), $l);')
  [ "$r" = "ok 10000" ] && t "linked accounts: a DMZ zone at +10000 is accepted (and suggested)" ok || t "dmz offset" no "$r"
fi
echo "RESULT: $pass passed, $fail failed"
