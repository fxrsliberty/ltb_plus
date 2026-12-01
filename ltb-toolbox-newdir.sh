#!/bin/bash
# LDAP ToolBox: create a new, empty directory on THIS machine (greenfield), ready for ltb-toolbox-install.sh.
#
#   ltb-toolbox-newdir.sh --domain example.com [--organization "Example Inc"]
#
# Installs OpenLDAP (slapd) with the base dc=example,dc=com, switches it to rfc2307bis (Active Directory-
# compatible groups: groupOfMembers + posixGroup), loads memberOf (dynlist), refint and the password policy
# module, and creates the branches users, groups, services and the Service Desk service account
# (cn=servicedesk,ou=services,<base>) with a random password in /etc/ltb-toolbox/servicedesk.pw (root only).
# The directory is managed by local root over ldapi:///; it has no administrator password (olcRootPW is
# removed after the package set-up). An empty admin group cn=admins,ou=groups,<base> is created: the
# installer then offers the one-time setup page or ltb-toolbox-admin for the first administrator.
#
# Refuses when a directory with data already exists on this machine.
# Next:  ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,<base> \
#          --bind-pw-file /etc/ltb-toolbox/servicedesk.pw --admin-group cn=admins,ou=groups,<base> ...
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
HERE=$(cd "$(dirname "$0")" && pwd)
die() { echo "ltb-toolbox-newdir: $*" >&2; exit 1; }
DOMAIN=""; ORG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;; --organization) ORG="$2"; shift 2 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;; *) die "unknown option $1" ;;
  esac
done
[ "$(id -u)" = 0 ] || die "run as root"
echo "$DOMAIN" | grep -qE '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$' || die "--domain: a DNS domain such as example.com"
ORG=${ORG:-$DOMAIN}
B=$(echo "$DOMAIN" | sed 's/^/dc=/; s/\./,dc=/g')
[ -x "$HERE/ltb-toolbox-schema.sh" ] || [ -f "$HERE/ltb-toolbox-schema.sh" ] || die "ltb-toolbox-schema.sh missing next to this script"
Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"

if dpkg -s slapd >/dev/null 2>&1 && systemctl is-active -q slapd; then
  n=$($Q -b cn=config "(olcSuffix=*)" olcSuffix 2>/dev/null | sed -n 's/^olcSuffix: //p' | while read -r s; do $Q -b "$s" dn 2>/dev/null | grep -c '^dn:'; done | awk '{t+=$1}END{print t+0}')
  [ "$n" -le 1 ] || die "a directory with $n entries already runs here: nothing changed"
fi

install -d -m 750 /etc/ltb-toolbox
pw() { head -c 32 /dev/urandom | base64 | tr -d '/+=\n' | cut -c1-28; }
TMPPW=$(pw)
debconf-set-selections <<D
slapd slapd/no_configuration boolean false
slapd slapd/domain string $DOMAIN
slapd shared/organization string $ORG
slapd slapd/password1 password $TMPPW
slapd slapd/password2 password $TMPPW
slapd slapd/purge_database boolean true
slapd slapd/move_old_database boolean true
D
echo "== OpenLDAP for $B"
apt-get install -y -q slapd ldap-utils >/dev/null
dpkg-reconfigure -f noninteractive slapd >/dev/null 2>&1
unset TMPPW
systemctl restart slapd
for i in $(seq 1 30); do $Q -b cn=config -s base dn >/dev/null 2>&1 && break; sleep 1; done
DB=$($Q -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p' | head -1)
[ -n "$DB" ] || die "slapd came up without the base $B"
# managed by local root only: no administrator password
if $Q -b "$DB" -s base olcRootPW | grep -q '^olcRootPW'; then
  printf 'dn: %s\nchangetype: modify\ndelete: olcRootPW\n' "$DB" | $M >/dev/null && echo "   no administrator password: managed by root on this machine (ldapi)"
fi

echo "== rfc2307bis"
bash "$HERE/ltb-toolbox-schema.sh" upgrade 2>&1 | grep -E "upgraded|already|ROLLING|ltb-toolbox-schema" | sed 's/^/   /' || true
$Q -b cn=schema,cn=config -s one cn | grep -q rfc2307bis || die "rfc2307bis not loaded"

echo "== modules: memberOf (dynlist), refint, password policy"
$Q -b cn=schema,cn=config -s one cn | grep -q dyngroup || ldapadd -Q -Y EXTERNAL -H ldapi:/// -f /etc/ldap/schema/dyngroup.ldif >/dev/null
DB=$($Q -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p' | head -1)
MOD=$($Q -b cn=config "(objectClass=olcModuleList)" dn | sed -n 's/^dn: //p' | head -1)
for m in dynlist refint ppolicy; do
  $Q -b "$MOD" -s base olcModuleLoad | grep -qE "olcModuleLoad: (\{[0-9]+\})?$m(\.la)?$" || printf 'dn: %s\nchangetype: modify\nadd: olcModuleLoad\nolcModuleLoad: %s\n' "$MOD" "$m" | $M >/dev/null
done
$Q -b "$DB" "(olcOverlay=*dynlist)" dn | grep -q ^dn: || ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null <<L
dn: olcOverlay=dynlist,$DB
objectClass: olcOverlayConfig
objectClass: olcDynamicList
olcOverlay: dynlist
olcDynListAttrSet: groupOfURLs memberURL member+memberOf@groupOfMembers*
L
$Q -b "$DB" "(olcOverlay=*refint)" dn | grep -q ^dn: || ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null <<L
dn: olcOverlay=refint,$DB
objectClass: olcOverlayConfig
objectClass: olcRefintConfig
olcOverlay: refint
olcRefintAttribute: member
L
echo "   memberOf, refint and the password policy module loaded (the installer sets the policy up)"

echo "== access rules (first: the stock rules give local root no write access to the data)"
# local root manages; the service account writes; people read and change their own password
$M >/dev/null <<L
dn: $DB
changetype: modify
replace: olcAccess
olcAccess: {0}to * by dn.exact=gidNumber=0+uidNumber=0,cn=peercred,cn=external,cn=auth manage by * break
olcAccess: {1}to attrs=userPassword by dn.exact="cn=servicedesk,ou=services,$B" write by self write by anonymous auth by * none
olcAccess: {2}to attrs=shadowLastChange by self write by dn.exact="cn=servicedesk,ou=services,$B" write by * read
olcAccess: {3}to * by dn.exact="cn=servicedesk,ou=services,$B" write by users read by * none
L
echo "   root manages; cn=servicedesk writes; signed-in people read; anonymous only signs in"
echo "== branches and the service account"
SDPW=$(pw); PWT=$(mktemp /etc/ltb-toolbox/.servicedesk.pw.XXXXXX); printf %s "$SDPW" > "$PWT"
trap 'rm -f "$PWT"' EXIT
ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null <<L
dn: ou=users,$B
objectClass: organizationalUnit
ou: users

dn: ou=groups,$B
objectClass: organizationalUnit
ou: groups

dn: ou=services,$B
objectClass: organizationalUnit
ou: services

dn: cn=servicedesk,ou=services,$B
objectClass: organizationalRole
objectClass: simpleSecurityObject
cn: servicedesk
description: LDAP ToolBox web applications (Service Desk, Self Service Password, White Pages, sign-in)
userPassword: $(slappasswd -s "$SDPW")

dn: cn=admins,ou=groups,$B
objectClass: top
objectClass: groupOfMembers
objectClass: posixGroup
cn: admins
gidNumber: 2000000
description: LDAP ToolBox administrators
L
unset SDPW
mv -f "$PWT" /etc/ltb-toolbox/servicedesk.pw; chmod 600 /etc/ltb-toolbox/servicedesk.pw   # only once the directory is complete
echo "   ou=users, ou=groups, ou=services; cn=servicedesk (password in /etc/ltb-toolbox/servicedesk.pw); cn=admins (empty)"

echo
echo "New directory $B ready ($($Q -b "$B" dn | grep -c '^dn:') entries). Next:"
echo "  ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file /etc/ltb-toolbox/servicedesk.pw \\"
echo "    --admin-group cn=admins,ou=groups,$B --upgrade-schema no ..."
