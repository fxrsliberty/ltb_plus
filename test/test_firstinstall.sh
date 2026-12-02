#!/bin/bash
# A TRUE first install on an existing production-style directory: a second directory dc=int,dc=example,dc=com (INT-shaped:
# cn=<login> people 10001-10036, groupOfNames + posixGroup groups, no counters, ou=DMZ with twins at person + 10000 and
# gid 6100 mirror with two placeholders, Service Desk's account read-only in ou=DMZ), and this host with NO
# /etc/ltb-toolbox, no Service Desk ToolBox configuration, no ToolBox state, no slapd loopback listener. Run 1: the
# install with a real site's answers (ranges 10001-19999 / 6001-6999 / 30001-39999, the dmz zone with adopt) must complete.
# Run 2: after a partial first install (kit unpacked, listener added, /etc/ltb-toolbox with only servicedesk.pw and
# linked-play.json -- as seen on a real first install) the re-run must complete. Puts this host back afterwards. Run as root.
set -u
K=$(dirname "$(readlink -f "$0")"); IB=dc=int,dc=example,dc=com; SDN="cn=servicedesk,ou=ServiceAccounts,$IB"; SAVE=/root/ltb-firstinst-save
H=$(hostname -f); R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
LQ="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; LM="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
LINKED=0; [ -f $K/plugins/linked/install.sh ] && LINKED=1
STATE="/etc/ltb-toolbox /var/lib/service-desk /var/lib/ltb-toolbox /usr/local/lib/ltb-toolbox /opt/ltb-toolbox /etc/service-desk/config.inc.local.php"
W=$(mktemp -d); chmod 700 $W
aside(){ for p in $STATE; do if [ -e "$p" ]; then mkdir -p "$SAVE/$1$(dirname "$p")"; rm -rf "$SAVE/$1$p"; mv "$p" "$SAVE/$1$p"; fi; done; }
put_back(){ for p in $STATE; do rm -rf "$p"; if [ -e "$SAVE/orig$p" ]; then mkdir -p "$(dirname "$p")"; mv "$SAVE/orig$p" "$p"; fi; done; }
db_drop(){ local dn; dn=$($LQ -b cn=config "(olcSuffix=$IB)" dn | sed -n 's/^dn: //p')
  [ -n "$dn" ] || return 0
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// -r "$dn" >/dev/null 2>&1 || {
    # older slapd: take the database out of the configuration offline
    systemctl stop slapd; f=$(grep -l "olcSuffix: $IB" /etc/ldap/slapd.d/cn=config/olcDatabase=*.ldif); d=${f%.ldif}; rm -rf "$f" "$d"; systemctl start slapd; }
  rm -rf /var/lib/ldap/int; }
db_make(){
  install -d -o openldap -g openldap -m 700 /var/lib/ldap/int
  # the INT suffix lies under this host's own dc=example,dc=com: slapd wants the more specific database first,
  # so it goes in as {1} (the host's own database moves to {2} until db_drop takes this one out again)
  cat <<EOF | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
dn: olcDatabase={1}mdb,cn=config
objectClass: olcDatabaseConfig
objectClass: olcMdbConfig
olcDatabase: {1}mdb
olcSuffix: $IB
olcDbDirectory: /var/lib/ldap/int
olcDbMaxSize: 100000000
olcDbIndex: objectClass eq
olcDbIndex: uid,cn,member,memberUid eq
olcAccess: {0}to * by dn.exact=gidNumber=0+uidNumber=0,cn=peercred,cn=external,cn=auth manage by * break
olcAccess: {1}to dn.subtree="ou=DMZ,$IB" attrs=userPassword by self write by anonymous auth by * none
olcAccess: {2}to dn.subtree="ou=DMZ,$IB" by dn.exact="$SDN" read by self read by * none
olcAccess: {3}to attrs=userPassword by dn.exact="$SDN" write by self write by anonymous auth by * none
olcAccess: {4}to * by dn.exact="$SDN" write by users read by * none
EOF
  {
  printf 'dn: %s\nobjectClass: dcObject\nobjectClass: organization\ndc: int\no: int\n\n' $IB
  for o in Users Groups ServiceAccounts DMZ; do printf 'dn: ou=%s,%s\nobjectClass: organizationalUnit\nou: %s\n\n' $o $IB $o; done
  for o in Users Groups; do printf 'dn: ou=%s,ou=DMZ,%s\nobjectClass: organizationalUnit\nou: %s\n\n' $o $IB $o; done
  printf 'dn: cn=nobody,ou=Users,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' $IB
  printf 'dn: cn=nobody,ou=DMZ,%s\nobjectClass: organizationalRole\ncn: nobody\n\n' $IB
  printf 'dn: %s\nobjectClass: inetOrgPerson\ncn: servicedesk\nsn: servicedesk\nuserPassword: %s\n\n' "$SDN" "$(slappasswd -s "$(cat $W/sd.pw)")"
  for i in $(seq 1 36); do p=$(printf 'p%02d' $i)
    printf 'dn: cn=%s,ou=Users,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\ncn: %s\nuid: %s\nsn: P%s\ngivenName: P\nuidNumber: %s\ngidNumber: 2005\nhomeDirectory: /home/%s\nloginShell: /bin/bash\n\n' $p $IB $p $p $i $((10000+i)) $p; done
  grp(){ printf 'dn: cn=%s,ou=Groups,%s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: %s\ngidNumber: %s\nmember: cn=nobody,ou=Users,%s\n' $1 $IB $1 $2 $IB; shift 2; for p in "$@"; do printf 'member: cn=%s,ou=Users,%s\nmemberUid: %s\n' $p $IB $p; done; echo; }
  grp sysadmins 6012 p01 p02 p03 p05; grp noc 6004 p04; grp developers 6013 p06; grp deactivated_users 2008
  grp employees 2005 $(for i in $(seq 1 36); do printf 'p%02d ' $i; done)
  for p in p01 p02 p03; do n=$((10000 + 10#${p#p})); printf 'dn: cn=%s.dmz,ou=Users,ou=DMZ,%s\nobjectClass: inetOrgPerson\nobjectClass: posixAccount\nobjectClass: shadowAccount\ncn: %s.dmz\nsn: P%s\nuid: %s.dmz\nuidNumber: %s\ngidNumber: 6100\nhomeDirectory: /home/%s.dmz\nloginShell: /bin/bash\n\n' $p $IB $p ${p#p} $p $((n+10000)) $p; done
  printf 'dn: cn=dmz-sysadmins,ou=Groups,ou=DMZ,%s\nobjectClass: groupOfNames\nobjectClass: posixGroup\ncn: dmz-sysadmins\ngidNumber: 6100\nmember: cn=nobody,ou=DMZ,%s\nmember: cn=nobody,ou=Users,%s\n' $IB $IB $IB
  for p in p01 p02 p03; do printf 'member: cn=%s.dmz,ou=Users,ou=DMZ,%s\nmemberUid: %s.dmz\n' $p $IB $p; done; echo
  } | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>$W/err; }
play_pre(){   # what the play does before the installer: /etc/ltb-toolbox with the password file and the zone list
  install -d -m 750 /etc/ltb-toolbox; install -m 600 $W/sd.pw /etc/ltb-toolbox/servicedesk.pw
  [ $LINKED = 1 ] && printf '[{"name":"dmz","label":"DMZ","source":"cn=sysadmins,ou=Groups,%s","suffix":".dmz","branch":"ou=Users,ou=DMZ,%s","group":"cn=dmz-sysadmins,ou=Groups,ou=DMZ,%s","uid_offset":10000,"rdn":"cn","adopt":true}]\n' $IB $IB $IB > /etc/ltb-toolbox/linked-play.json
  return 0; }
inst(){ local z=(); [ $LINKED = 1 ] && z=(--linked-accounts /etc/ltb-toolbox/linked-play.json)
  bash $K/ltb-toolbox-install.sh --bind-dn "$SDN" --bind-pw-file /etc/ltb-toolbox/servicedesk.pw --admin-group "cn=sysadmins,ou=Groups,$IB" \
    --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common --upgrade-schema no --staff-group "cn=employees,ou=Groups,$IB" --operator-group "cn=noc,ou=Groups,$IB" \
    --disabled-group "cn=deactivated_users,ou=Groups,$IB" --theme blue --uid-range 10001-19999 --gid-range 6001-6999 --svc-range 30001-39999 "${z[@]}" </dev/null > $W/$1.log 2>&1; }
checks(){   # $1 = run name
  local r=$2
  [ $r = 0 ] && grep -q '^done: ' $W/$1.log && t "$1: the install completed (exit 0)" ok || t "$1: install" no "rc=$r: $(grep -v '^ ' $W/$1.log | tail -2 | tr '\n' ' ') $(tail -2 $W/$1.log | tr '\n' ' ')"
  grep -q 'number blocks: people 10001-19999, groups 6001-6999, service accounts 30001-39999' $W/$1.log && \
    [ "$($LQ -b "cn=users,cn=numbering,$IB" -s base uidNumber | sed -n 's/^uidNumber: //p')" = 10036 ] && [ "$($LQ -b "cn=groups,cn=numbering,$IB" -s base gidNumber | sed -n 's/^gidNumber: //p')" = 6100 ] && \
    t "$1: counters made above INT's numbers (people 10036, groups 6100)" ok || t "$1: counters" no
  grep -q "^BASE='$IB'" /etc/ltb-toolbox/toolbox.conf && grep -q '^UID_MIN=10001' /etc/ltb-toolbox/toolbox.conf && t "$1: toolbox.conf written (base, ranges)" ok || t "$1: toolbox.conf" no
  [ "$(curl -sk $R -o /dev/null -w '%{http_code}' https://$H/servicedesk/)" = 302 ] && [ "$(curl -sk $R -o /dev/null -w '%{http_code}' https://$H/)" = 200 ] && t "$1: the pages answer" ok || t "$1: pages" no
  if [ $LINKED = 1 ]; then
    g=ok; for p in p01 p02 p03; do $LQ -b "cn=$p.dmz,ou=Users,ou=DMZ,$IB" -s base givenName | grep -qx 'givenName: P' || g=no; done
    a=$($LQ -b "cn=p05.dmz,ou=Users,ou=DMZ,$IB" -s base uidNumber gidNumber)
    [ $g = ok ] && echo "$a" | grep -qx 'uidNumber: 20005' && echo "$a" | grep -qx 'gidNumber: 6100' && ! $LQ -b "ou=Users,ou=DMZ,$IB" "(pwdAccountLockedTime=*)" dn | grep -q ^dn: && grep -q 'zone dmz: added (linkedzoneadded)' $W/$1.log && \
      t "$1: DMZ zone adopted by the install (givenName on 3 twins, cn=p05.dmz at 20005 / 6100, nobody locked)" ok || t "$1: zone" no "$(grep -A3 'zone dmz' $W/$1.log | head -6 | tr '\n' ' ')"
  fi
}
cleanup(){
  db_drop; put_back; cp -p $SAVE/slapd.default /etc/default/slapd 2>/dev/null && systemctl restart slapd
  B=dc=example,dc=com; bash $K/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file $K/servicedesk.pw --admin-group cn=admins,ou=groups,$B --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common </dev/null > $W/restore.log 2>&1 \
    || echo "  NOTE: putting this host back failed (see $SAVE/restore.log)"
  cp $W/*.log $SAVE/ 2>/dev/null; rm -rf $W; }
trap cleanup EXIT

rm -rf $SAVE; mkdir -p $SAVE; chmod 700 $SAVE; cp -p /etc/default/slapd $SAVE/slapd.default
head -c 24 /dev/urandom | base64 | tr -d '/+=\n' > $W/sd.pw
db_drop; db_make || { echo "RESULT: 0 passed, 1 failed (fixture: $(cat $W/err))"; exit 1; }
# run 1: a true first install -- no ToolBox state, no loopback listener
aside orig
sed -i 's#ldap://127.0.0.1/ ##' /etc/default/slapd; systemctl restart slapd
! grep -q 'ldap://127.0.0.1/' /etc/default/slapd && [ ! -e /etc/ltb-toolbox ] && [ ! -e /etc/service-desk/config.inc.local.php ] && ! $LQ -b "cn=numbering,$IB" -s base dn >/dev/null 2>&1 && t "before: no /etc/ltb-toolbox, no ToolBox config, no counters, no loopback listener" ok || t "before" no
play_pre; inst run1; checks run1 $?
grep -q 'ldap://127.0.0.1/' /etc/default/slapd && t "run1: loopback listener added" ok || t "run1: listener" no
# run 2: after a partial first install (a stopped first run's state): kit unpacked, listener there, /etc/ltb-toolbox with the two files
db_drop; aside run1; db_make || { echo "RESULT: $pass passed, $((fail+1)) failed (fixture again)"; exit 1; }
play_pre; inst run2; checks run2 $?
echo "RESULT: $pass passed, $fail failed"
