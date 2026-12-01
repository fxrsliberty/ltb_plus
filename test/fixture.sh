#!/bin/bash
# Test directory for developing the LDAP ToolBox installer and modules -- generic sample data only.
# Installs OpenLDAP (slapd) with suffix dc=example,dc=com on THIS machine, loads people, groups in
# several branches (AD-compatible: groupOfMembers + posixGroup, on rfc2307bis) and a Service Desk bind account.
# Admin and bind passwords are random and stored root-only in /root/ltb-test/ (test machine only).
# Re-running rebuilds the directory from scratch.   Usage (root): fixture.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
S=/root/ltb-test; install -d -m 700 $S
pw(){ head -c 24 /dev/urandom | base64 | tr -d '/+=' | cut -c1-24; }
[ -s $S/admin.pw ] || pw > $S/admin.pw; [ -s $S/servicedesk.pw ] || pw > $S/servicedesk.pw; chmod 600 $S/*.pw
for f in $S/*.pw; do printf %s "$(cat $f)" > $f; done   # no trailing newline: ldap* -y sends the whole file
debconf-set-selections <<D
slapd slapd/no_configuration boolean false
slapd slapd/domain string example.com
slapd shared/organization string Example
slapd slapd/password1 password $(cat $S/admin.pw)
slapd slapd/password2 password $(cat $S/admin.pw)
slapd slapd/purge_database boolean true
slapd slapd/move_old_database boolean true
D
dpkg -s slapd >/dev/null 2>&1 || apt-get install -y -q slapd ldap-utils >/dev/null 2>&1
# always (re)configure from the answers above: a first install can come up with the host's own domain
dpkg-reconfigure -f noninteractive slapd >/dev/null 2>&1
systemctl restart slapd || systemctl start slapd; for i in $(seq 1 30); do ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1 && break; sleep 1; done
[ "$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config '(olcDatabase={1}mdb)' olcSuffix | sed -n 's/^olcSuffix: //p')" = dc=example,dc=com ] || { echo "ABORT: suffix is not dc=example,dc=com"; exit 1; }
B=dc=example,dc=com; A="cn=admin,$B"
add(){ ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null; }
# the admin password from /root/ltb-test (debconf answers are not reliable on a reconfigure)
printf 'dn: olcDatabase={1}mdb,cn=config\nchangetype: modify\nreplace: olcRootPW\nolcRootPW: %s\n' "$(slappasswd -s "$(cat $S/admin.pw)")" | ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null
systemctl is-active -q slapd || { echo "ABORT: slapd not running"; journalctl -u slapd -n 5 -o cat --no-pager; exit 1; }
# rfc2307bis from the start (AD-compatible groups: groupOfMembers + posixGroup), with our schema tool
TOOL=$(ls "$(dirname "$0")/ltb-toolbox-schema.sh" "$(dirname "$0")/../ltb-toolbox-schema.sh" 2>/dev/null | head -1 || true)
[ -n "$TOOL" ] || { echo "ABORT: ltb-toolbox-schema.sh not found"; exit 1; }
bash "$TOOL" upgrade 2>&1 | grep -E "upgraded|ROLLING|ltb-toolbox-schema" || true
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=schema,cn=config -s one cn | grep -q 'rfc2307bis' || { echo "ABORT: rfc2307bis not loaded"; exit 1; }
ldapadd -Q -Y EXTERNAL -H ldapi:/// -f /etc/ldap/schema/dyngroup.ldif >/dev/null   # memberURL, needed by dynlist
# password policy (lock, disable, expiry): module + overlay; the default policy entry is added with the data
ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>&1 <<L || true
dn: cn=module{0},cn=config
changetype: modify
add: olcModuleLoad
olcModuleLoad: ppolicy
L
# memberOf for groupOfMembers (dynlist, as on current OpenLDAP); refint keeps members tidy on deletes
ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>&1 <<L || true
dn: cn=module{0},cn=config
changetype: modify
add: olcModuleLoad
olcModuleLoad: dynlist
-
add: olcModuleLoad
olcModuleLoad: refint
L
ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null <<L
dn: olcOverlay=dynlist,olcDatabase={1}mdb,cn=config
objectClass: olcOverlayConfig
objectClass: olcDynamicList
olcOverlay: dynlist
olcDynListAttrSet: groupOfURLs memberURL member+memberOf@groupOfMembers*

dn: olcOverlay=ppolicy,olcDatabase={1}mdb,cn=config
objectClass: olcOverlayConfig
objectClass: olcPPolicyConfig
olcOverlay: ppolicy
olcPPolicyDefault: cn=default,ou=policies,dc=example,dc=com
olcPPolicyHashCleartext: TRUE
olcPPolicyUseLockout: TRUE

dn: olcOverlay=refint,olcDatabase={1}mdb,cn=config
objectClass: olcOverlayConfig
objectClass: olcRefintConfig
olcOverlay: refint
olcRefintAttribute: member
L
# local root (ldapi) manages the data; the bind account reads everything and writes people and groups
ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null <<L
dn: olcDatabase={1}mdb,cn=config
changetype: modify
add: olcAccess
olcAccess: {0}to * by dn.exact=gidNumber=0+uidNumber=0,cn=peercred,cn=external,cn=auth manage by * break
olcAccess: {1}to attrs=userPassword by dn.exact="cn=servicedesk,ou=services,$B" write by self write by anonymous auth by * none
olcAccess: {2}to dn.subtree="ou=users,$B" by dn.exact="cn=servicedesk,ou=services,$B" write by users read by * break
olcAccess: {3}to * by dn.exact="cn=servicedesk,ou=services,$B" write by users read by * break
L
SDH=$(slappasswd -s "$(cat $S/servicedesk.pw)")
U(){ # uid first last uidNumber
cat <<P
dn: uid=$1,ou=users,$B
objectClass: inetOrgPerson
objectClass: posixAccount
objectClass: shadowAccount
uid: $1
cn: $2 $3
givenName: $2
sn: $3
mail: $1@example.com
uidNumber: $4
gidNumber: 2000000
homeDirectory: /home/$1
loginShell: /bin/bash

P
}
{
cat <<P
dn: ou=users,$B
objectClass: organizationalUnit
ou: users

dn: ou=groups,$B
objectClass: organizationalUnit
ou: groups

dn: ou=policies,$B
objectClass: organizationalUnit
ou: policies

dn: cn=default,ou=policies,$B
objectClass: pwdPolicy
objectClass: device
cn: default
pwdAttribute: userPassword
pwdLockout: TRUE
pwdMaxFailure: 5
pwdLockoutDuration: 900
pwdFailureCountInterval: 900
pwdMaxAge: 0
pwdInHistory: 5
pwdCheckQuality: 1
pwdMinLength: 12

dn: ou=services,$B
objectClass: organizationalUnit
ou: services

dn: ou=departments,ou=groups,$B
objectClass: organizationalUnit
ou: departments
description: Department groups

dn: cn=servicedesk,ou=services,$B
objectClass: organizationalRole
objectClass: simpleSecurityObject
cn: servicedesk
description: Bind account for the LDAP ToolBox applications
userPassword: $SDH

P
U alice Alice Adams 1000000; U bob Bob Brown 1000001; U carol Carol Clark 1000002; U dave Dave Davis 1000003
U erin Erin Evans 1000004; U frank Frank Foster 1000005; U grace Grace Green 1000006; U heidi Heidi Hill 1000007
cat <<P
P
G(){ # cn branch gid description members...
  local cn=$1 br=$2 gid=$3 desc=$4; shift 4
  printf 'dn: cn=%s,%s\nobjectClass: top\nobjectClass: groupOfMembers\nobjectClass: posixGroup\ncn: %s\ngidNumber: %s\ndescription: %s\n' "$cn" "$br" "$cn" "$gid" "$desc"
  for u in "$@"; do printf 'member: uid=%s,ou=users,%s\nmemberUid: %s\n' "$u" "$B" "$u"; done; echo
}
G staff "ou=groups,$B" 2000000 "Everyone" alice bob carol dave erin frank grace heidi
G admins "ou=groups,$B" 2000001 "Directory administrators" alice
G printers "ou=groups,$B" 2000002 "Printer operators" grace
G engineering "ou=departments,ou=groups,$B" 2000003 "Engineering department" carol dave
G sales "ou=departments,ou=groups,$B" 2000004 "Sales department" erin frank
cat <<P
P
} | add
echo "test directory ready: $(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b $B dn | grep -c ^dn:) entries under $B"
echo "groups: $(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b $B '(objectClass=groupOfMembers)' dn | sed -n 's/^dn: //p' | tr '\n' ';')"
printf "admin login: "; ldapwhoami -x -H ldapi:/// -D "$A" -y $S/admin.pw 2>&1 | tail -1
echo "password policy attributes: $(ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=Subschema -s base attributeTypes | grep -oE "NAME \x27(pwdAccountLockedTime|pwdAccountDisabled)\x27" | tr "\n" " ")"
echo "memberOf for carol: $(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b uid=carol,ou=users,$B -s base memberOf | grep -c memberOf)"
