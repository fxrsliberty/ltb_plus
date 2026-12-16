#!/bin/bash
# LDAP ToolBox installer -- part 1: the LTB web applications behind one sign-in, and a landing page.
#
# Installs Service Desk, Self Service Password and White Pages from the LDAP Tool Box project's APT
# repository, serves them on one HTTPS site with an "LDAP ToolBox" landing page, and puts Service Desk
# and White Pages behind a single Apache form sign-in (mod_auth_form + mod_authnz_ldap + an encrypted
# session cookie). Self Service Password stays open: people must reach it to change a forgotten or
# expired password. Upstream's own look (Bootstrap and the LTB logo shipped with the applications).
#
# Run as root on Debian 12 / Ubuntu 24.04. Re-running is safe: it rewrites the files it owns.
#
#   ltb-toolbox-install.sh --bind-dn DN --bind-pw-file FILE --admin-group DN [options]
#     --ldap-url URL       directory the web server talks to        (default ldap://127.0.0.1)
#     --base DN            directory base                           (default: read from the server)
#     --user-base DN       where people's accounts live             (default: ou=users,<base>; ou=people
#                          when only that exists)
#     --bind-dn DN         service account the applications and the sign-in use to search
#     --bind-pw-file FILE  file holding that account's password (read once, never printed)
#     --admin-group DN     groupOfNames whose members may use Service Desk
#     --server-name NAME   site name                                (default: hostname -f)
#     --cert FILE --key FILE  TLS certificate and key               (default: the system snakeoil pair)
#                          A directory that already has a certificate keeps it unless --cert is given
#     --ca FILE            CA certificate clients use to check the directory (default: --cert itself,
#                          right for a self-signed pair)
#     --ldaps yes|no       a local directory listens for the network on LDAPS only (port 636); plain LDAP
#                          stays on the server's own loopback for the web applications. Default: yes
#     --service-desk-fork DIR  run Service Desk from this source tree (our fork) instead of the package:
#                          built in /opt/ltb-toolbox/service-desk over the packaged libraries; enables the
#                          Settings page for the admin group
#     --ltb-common DIR     with --service-desk-fork: an ltb-common source tree (our branch) laid over the
#                          packaged library (its src/Ltb), for the directory helpers the fork uses
#     --upgrade-schema yes|no|ask  a local directory on the stock "nis" schema is upgraded to rfc2307bis
#                          (ltb-toolbox-schema.sh: test-load first, rollback on failure). Default: ask
#     --first-admin NAME   create this administrator (ltb-toolbox-admin); the password is asked for (twice)
#     --first-admin-pw-file FILE  unless given here. Without --first-admin, an install that finds no
#                          administrator offers to create one, or says to run:  sudo ltb-toolbox-admin
#     --staff-group DN     an existing group of everyone (new people join it; primary group of Linux
#                          logins). Default: cn=staff next to the admin group, created when missing
#     --operator-group DN  an existing group whose members may sign in to Service Desk as operators
#                          (default: cn=operators next to the admin group, created when missing)
#     --disabled-group DN  an existing group that marks disabled accounts (default: cn=disabled-accounts
#                          next to the admin group, created when missing)
#     --group-placeholder DN  member put in an otherwise empty groupOfNames group (groupOfNames needs one).
#                          Default: found from the directory's existing groups (an entry that is not a person)
#     --departments-base DN  where department groups live (created when missing). Default: ou=departments
#                          next to the admin group
#     plugin options       options a plugin in plugins/<name>/ declares (a "# option: --name ..." line in
#                          its install.sh) are handed to that plugin
#     --uid-range MIN-MAX  people's numbers (default 1000000-1999999); --gid-range MIN-MAX groups (default
#     --svc-range MIN-MAX  2000000-2999999); service accounts with a Linux login (default 3000000-3999999).
#                          A counter starts above the highest number already in its range; existing entries
#                          are never renumbered. Kept in /etc/ltb-toolbox/toolbox.conf: a later run without
#                          these options keeps them
#     --web-chain FILE     intermediate certificate(s) for the web site (SSLCertificateChainFile)
#     --server-alias "N ..."  more names the web site answers to (e.g. ldap.example.com dir2)
#     --web-cert FILE --web-key FILE  certificate for the web site only (default: --cert/--key); the
#                          directory's own certificate is not touched by these
#     --theme NAME|DIR     color theme in use (every kit theme is installed; Service Desk Settings picks
#                          among them): a folder with a theme.css (NAME = a folder under
#                          themes/ in this kit: green (the applications' own look, default), blue, red, grey or orange)
set -euo pipefail

FIRST_ADMIN=""; FIRST_ADMIN_PW_FILE=""; SD_FORK=""; UPGRADE_SCHEMA=ask
LDAP_URL="ldap://127.0.0.1"; BASE=""; USER_BASE=""; BIND_DN=""; BIND_PW_FILE=""; ADMIN_GROUP=""
SERVER_ALIAS=""; WEB_CERT=""; WEB_KEY=""; PLUGIN_ARGS=(); UID_RANGE=""; GID_RANGE=""; SVC_RANGE=""; WEB_CHAIN=""; DEPT_BASE_ARG=""; PLACEHOLDER_ARG=""; STAFF_GROUP_ARG=""; OPERATOR_GROUP_ARG=""; DISABLED_GROUP_ARG=""; THEME=""; CERT_GIVEN=0
LTB_COMMON=""; LDAPS=yes; CA=""; SERVER_NAME="$(hostname -f)"; CERT=/etc/ssl/certs/ssl-cert-snakeoil.pem; KEY=/etc/ssl/private/ssl-cert-snakeoil.key
die() { echo "ltb-toolbox-install: $*" >&2; exit 1; }
while [ $# -gt 0 ]; do
  case "$1" in
    --ldap-url) LDAP_URL="$2"; shift 2 ;;        --base) BASE="$2"; shift 2 ;;
    --user-base) USER_BASE="$2"; shift 2 ;;      --bind-dn) BIND_DN="$2"; shift 2 ;;
    --bind-pw-file) BIND_PW_FILE="$2"; shift 2 ;; --admin-group) ADMIN_GROUP="$2"; shift 2 ;;
    --service-desk-fork) SD_FORK="$2"; shift 2 ;;  --ltb-common) LTB_COMMON="$2"; shift 2 ;;
    --upgrade-schema) UPGRADE_SCHEMA="$2"; shift 2 ;;
    --first-admin) FIRST_ADMIN="$2"; shift 2 ;;  --first-admin-pw-file) FIRST_ADMIN_PW_FILE="$2"; shift 2 ;;
    --server-name) SERVER_NAME="$2"; shift 2 ;;  --cert) CERT="$2"; CERT_GIVEN=1; shift 2 ;; --key) KEY="$2"; shift 2 ;;
    --ca) CA="$2"; shift 2 ;;                    --ldaps) LDAPS="$2"; shift 2 ;;
    --staff-group) STAFF_GROUP_ARG="$2"; shift 2 ;;
    --operator-group) OPERATOR_GROUP_ARG="$2"; shift 2 ;;  --disabled-group) DISABLED_GROUP_ARG="$2"; shift 2 ;;
    --theme) THEME="$2"; shift 2 ;;
    --group-placeholder) PLACEHOLDER_ARG="$2"; shift 2 ;;
    --departments-base) DEPT_BASE_ARG="$2"; shift 2 ;;
    --server-alias) SERVER_ALIAS="$2"; shift 2 ;;
    --web-cert) WEB_CERT="$2"; shift 2 ;;  --web-key) WEB_KEY="$2"; shift 2 ;;  --web-chain) WEB_CHAIN="$2"; shift 2 ;;
    --uid-range) UID_RANGE="$2"; shift 2 ;;  --gid-range) GID_RANGE="$2"; shift 2 ;;  --svc-range) SVC_RANGE="$2"; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d'; exit 0 ;;
    *) # an option a plugin of this kit declares goes to the plugins step
       if [ $# -ge 2 ] && grep -qsx "# option: ${1%%=*}\( .*\)\?" "$(cd "$(dirname "$0")" && pwd)"/plugins/*/install.sh; then PLUGIN_ARGS+=("$1" "$2"); shift 2
       else die "unknown option $1 (see --help)"; fi ;;
  esac
done
[ "$(id -u)" = 0 ] || die "run as root"
for r in "$UID_RANGE" "$GID_RANGE" "$SVC_RANGE"; do [ -z "$r" ] || [[ "$r" =~ ^[0-9]+-[0-9]+$ ]] || die "a number range is MIN-MAX (got $r)"; done
[ -z "$WEB_CHAIN" ] || [ -r "$WEB_CHAIN" ] || die "--web-chain: cannot read $WEB_CHAIN"
[ -n "$BIND_DN" ] && [ -n "$ADMIN_GROUP" ] && [ -r "$BIND_PW_FILE" ] || die "--bind-dn, --bind-pw-file and --admin-group are required"
BIND_PW="$(tr -d '\n' < "$BIND_PW_FILE")"; [ -n "$BIND_PW" ] || die "empty password file"
# every theme of the kit is installed (the Settings page picks among them); --theme is the one in use
KIT_THEMES="$(cd "$(dirname "$0")" && pwd)/themes"; THEME=${THEME:-green}
case "$THEME" in */*) THEME_DIR="${THEME%/}"; THEME=$(basename "$THEME_DIR") ;; *) THEME_DIR="$KIT_THEMES/$THEME" ;; esac
[[ "$THEME" =~ ^[a-z0-9_-]+$ ]] || die "theme: a name of lowercase letters, digits, - or _ ($THEME)"
[ -r "$THEME_DIR/theme.css" ] || die "theme: no theme.css in $THEME_DIR"
export DEBIAN_FRONTEND=noninteractive
step() { echo "== $*"; }

step "packages"
apt-get install -y -q curl gpg ldap-utils ssl-cert apache2 php-fpm php-ldap php-mbstring php-curl php-gd php-intl >/dev/null
KR=/usr/share/keyrings/ltb-project-debian-keyring.gpg
[ -s $KR ] || curl -fsS https://ltb-project.org/documentation/_static/ltb-project-debian-keyring.gpg | gpg --dearmor > $KR
cat > /etc/apt/sources.list.d/ltb-project.sources <<EOF
Types: deb
URIs: https://ltb-project.org/debian/stable
Suites: stable
Components: main
Signed-By: $KR
Architectures: amd64
EOF
apt-get update -q >/dev/null
apt-get install -y -q service-desk self-service-password white-pages >/dev/null
PHPV=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
echo "   service-desk $(dpkg-query -W -f='${Version}' service-desk), self-service-password $(dpkg-query -W -f='${Version}' self-service-password), white-pages $(dpkg-query -W -f='${Version}' white-pages), php $PHPV"

step "directory"
# A directory on this machine that listens only on LDAPS / the local socket: the web applications talk
# plain LDAP over loopback, so ldap://127.0.0.1/ is added to slapd's listeners first (backup kept)
if [ "$LDAP_URL" = "ldap://127.0.0.1" ] && ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1 \
   && ! ss -ltn | grep -qE '(127\.0\.0\.1|0\.0\.0\.0|\[::\]|\*):389 '; then
  LB=/root/backups/ldap/listeners-$(date +%Y%m%d%H%M%S); install -d -m 700 "$LB"; cp -p /etc/default/slapd "$LB/"
  if grep -q '^SLAPD_SERVICES=' /etc/default/slapd; then sed -i 's#^SLAPD_SERVICES="#SLAPD_SERVICES="ldap://127.0.0.1/ #' /etc/default/slapd
  else echo 'SLAPD_SERVICES="ldap://127.0.0.1/ ldaps:/// ldapi:///"' >> /etc/default/slapd; fi
  systemctl restart slapd; sleep 2
  if [ "$(systemctl is-active slapd)" = active ] && ss -ltn | grep -q '127.0.0.1:389 '; then
    echo "   slapd now also listens on 127.0.0.1:389 for the web applications (backup $LB)"
  else
    cp -p "$LB/slapd" /etc/default/slapd; systemctl restart slapd; die "could not add the loopback listener (put back: $(grep ^SLAPD_SERVICES /etc/default/slapd))"
  fi
fi
ldapwhoami -x -H "$LDAP_URL" -D "$BIND_DN" -y <(printf %s "$BIND_PW") >/dev/null 2>&1 || die "cannot sign in to $LDAP_URL as $BIND_DN"
q() { ldapsearch -x -LLL -o ldif-wrap=no -H "$LDAP_URL" -D "$BIND_DN" -y <(printf %s "$BIND_PW") "$@"; }
# the directory the service account belongs to (a server may hold several), else the first one
[ -n "$BASE" ] || BASE=$(q -b "" -s base namingContexts | sed -n 's/^namingContexts: //p' | { grep -v '^cn=' || true; } \
  | awk -v b="$(echo "$BIND_DN" | tr A-Z a-z)" '{ l=tolower($0); if (substr(b, length(b)-length(l)+1) == l && length(l) > length(best)) best=$0; if (first=="") first=$0 } END { print (best!="" ? best : first) }')
[ -n "$BASE" ] || die "could not read the directory base; give --base"
if [ -z "$USER_BASE" ]; then  # ou=users, else ou=people (older builds and other directories)
  USER_BASE="ou=users,$BASE"
  q -b "$USER_BASE" -s base dn >/dev/null 2>&1 || ! q -b "ou=people,$BASE" -s base dn >/dev/null 2>&1 || USER_BASE="ou=people,$BASE"
fi
q -b "$USER_BASE" -s base dn >/dev/null 2>&1 || die "user base $USER_BASE not found; give --user-base"
q -b "$ADMIN_GROUP" -s base dn >/dev/null 2>&1 || die "admin group $ADMIN_GROUP not found"
for g in "$STAFF_GROUP_ARG" "$OPERATOR_GROUP_ARG" "$DISABLED_GROUP_ARG"; do [ -z "$g" ] || q -b "$g" -s base dn >/dev/null 2>&1 || die "group $g not found"; done
echo "   base $BASE, people in $USER_BASE, Service Desk for members of $ADMIN_GROUP"

# Number blocks (directory numbers stay far above every machine's own 0-65535)
# features open to administrators AND operators by default (the rest: administrators only)
OPERATOR_FEATURES="use_create use_update use_disableaccount use_lockaccount use_resetpassword use_checkpassword use_searchall use_searchlocked use_searchdisabled use_searchexpired use_searchwillexpire use_searchidle use_searchinvalid use_groupmembership use_groupmanagement"
SIZE_LIMIT=10000                          # entries per search (applications and, locally, slapd for the bind account)
UID_MIN=1000000; UID_MAX=1999999          # users (people)
GID_MIN=2000000; GID_MAX=2999999          # groups
SVC_MIN=3000000; SVC_MAX=3999999          # service accounts with a Linux login
# blocks of an earlier run are kept (toolbox.conf); --uid-range / --gid-range / --svc-range set them
# (a first install has no toolbox.conf yet: nothing to read -- every read here must not fail under set -e)
if [ -r /etc/ltb-toolbox/toolbox.conf ]; then
  for k in UID_MIN UID_MAX GID_MIN GID_MAX SVC_MIN SVC_MAX; do
    v=$(sed -n "s/^$k='\{0,1\}\([0-9][0-9]*\)'\{0,1\}$/\1/p" /etc/ltb-toolbox/toolbox.conf | head -1 || true)
    [ -n "$v" ] && printf -v "$k" '%s' "$v"
  done
fi
for r in "UID $UID_RANGE --uid-range" "GID $GID_RANGE --gid-range" "SVC $SVC_RANGE --svc-range"; do
  set -- $r; [ $# = 3 ] || continue
  [[ "$2" =~ ^([0-9]+)-([0-9]+)$ ]] && [ "${BASH_REMATCH[1]}" -ge 1000 ] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ] || die "$3: MIN-MAX with 1000 <= MIN <= MAX (got $2)"
  printf -v "$1_MIN" '%s' "${BASH_REMATCH[1]}"; printf -v "$1_MAX" '%s' "${BASH_REMATCH[2]}"
done
# people and service accounts share uidNumber: their blocks must not overlap
[ "$UID_MAX" -lt "$SVC_MIN" ] || [ "$SVC_MAX" -lt "$UID_MIN" ] || die "--uid-range $UID_MIN-$UID_MAX and --svc-range $SVC_MIN-$SVC_MAX overlap"
next_in_block() {  # attribute low high: highest in use inside the block + 1 (the low end when empty)
  q -b "$BASE" "($1=*)" "$1" | awk -v a="$1:" -v lo=$2 -v hi=$3 '$1==a{if($2>=lo && $2<=hi && $2>m)m=$2}END{print (m<lo?lo:m+1)}'
}

step "schema"
# rfc2307bis (posixGroup as an add-on class, groupOfMembers with optional members, like an Active
# Directory group). A local directory still on the stock nis schema is upgraded with ltb-toolbox-schema.sh.
HERE=$(cd "$(dirname "$0")" && pwd)
if ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=schema,cn=config -s one cn 2>/dev/null | grep -qE '^cn: \{[0-9]+\}nis$'; then
  bash "$HERE/ltb-toolbox-schema.sh" check | sed 's/^/  /'
  ans="$UPGRADE_SCHEMA"
  if [ "$ans" = ask ]; then
    if [ -r /dev/tty ] && [ -t 1 ]; then read -rp "  Upgrade the directory to rfc2307bis now? [Y/n] " ans < /dev/tty; [[ "$ans" =~ ^[Nn] ]] && ans=no || ans=yes
    else ans=no; echo "  no terminal to ask: left on nis (re-run with --upgrade-schema yes to upgrade)"; fi
  fi
  if [ "$ans" = yes ]; then bash "$HERE/ltb-toolbox-schema.sh" upgrade 2>&1 | grep -v olcRefintAttribute | sed 's/^/  /' || die "schema upgrade failed (directory restored)"; fi
fi
GON=$(q -b "$BASE" "(objectClass=groupOfNames)" 1.1 2>/dev/null | grep -c ^dn: || true)
GOM=$(q -b "$BASE" "(objectClass=groupOfMembers)" 1.1 2>/dev/null | grep -c ^dn: || true)
PLACEHOLDER=""; PLACEHOLDER_ALWAYS=false
if q -b cn=Subschema -s base objectClasses 2>/dev/null | grep -q "NAME 'groupOfMembers'" && [ "${GON:-0}" -gt 0 ] && [ "${GOM:-0}" = 0 ]; then
  # an existing directory whose groups are groupOfNames: new groups match them (hybrid rfc2307bis:
  # groupOfNames + posixGroup -- member DNs and memberUid names), and memberOf keeps covering them
  GROUP_OC="groupOfNames"
  PLACEHOLDER="$PLACEHOLDER_ARG"
  if [ -z "$PLACEHOLDER" ]; then   # the member value most used in the groups that is not a person (it may be a
    # name only, with no entry behind it -- e.g. cn=nobody)
    PLACEHOLDER=$(q -b "$BASE" "(objectClass=groupOfNames)" member | sed -n 's/^member: //p' | sort | uniq -c | sort -rn | awk '{ $1=""; sub(/^ /, ""); print }' \
      | while read -r m; do q -b "$m" -s base "(|(objectClass=inetOrgPerson)(objectClass=posixAccount))" 1.1 2>/dev/null | grep -q ^dn: || { echo "$m"; break; }; done || true)
  fi
  # in every group already (kept there, hidden on the group page) or only while a group is empty
  PLACEHOLDER_ALWAYS=false
  [ -n "$PLACEHOLDER" ] && [ "$(q -b "$BASE" "(&(objectClass=groupOfNames)(member=$PLACEHOLDER))" 1.1 2>/dev/null | grep -c ^dn: || true)" = "$GON" ] && PLACEHOLDER_ALWAYS=true
  echo "   rfc2307bis, existing groups are groupOfNames ($GON): new groups are groupOfNames + posixGroup (hybrid)$( [ -n "$PLACEHOLDER" ] && echo ", placeholder $PLACEHOLDER ($( [ $PLACEHOLDER_ALWAYS = true ] && echo 'in every group' || echo 'while empty'))" || echo ", no placeholder: a new group needs a first member")"
elif q -b cn=Subschema -s base objectClasses 2>/dev/null | grep -q "NAME 'groupOfMembers'"; then
  GROUP_OC="groupOfMembers"; echo "   rfc2307bis: new groups are groupOfMembers + posixGroup"
else
  GROUP_OC=""; echo "   nis: Service Desk will not create groups (only AD-compatible groupOfMembers + posixGroup, which need rfc2307bis)"
fi
# memberOf (dynlist) for groupOfMembers too, on a local directory
# Never on a directory that already has groupOfNames groups: a memberOf rule covers ONE group class, so
# switching it would take memberOf away from every existing group (sign-in filters, applications)
if [ "$GROUP_OC" = groupOfNames ] || { [ "$GROUP_OC" = groupOfMembers ] && [ "${GON:-0}" -gt 0 ]; }; then
  echo "   memberOf left as it is: the directory's $GON groups are groupOfNames"
elif [ "$GROUP_OC" = groupOfMembers ] && ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config "(olcDynListAttrSet=*)" dn 2>/dev/null | grep -q ^dn:; then
  if ! ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=config "(olcDynListAttrSet=*)" olcDynListAttrSet | grep -q "memberOf@groupOfMembers"; then
    OV=$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config "(olcDynListAttrSet=*)" dn | sed -n 's/^dn: //p' | head -1)
    # one rule only: with several, OpenLDAP 2.6 uses just the first for memberOf search filters
    printf 'dn: %s\nchangetype: modify\nreplace: olcDynListAttrSet\nolcDynListAttrSet: groupOfURLs memberURL member+memberOf@groupOfMembers*\n' "$OV" \
      | ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null && echo "   memberOf now covers groupOfMembers" || echo "   could not extend memberOf to groupOfMembers"
  fi
fi

step "directory over LDAPS"
# A local directory answers the network on LDAPS (636) only: certificate and key copied to /etc/ldap/tls
# (key readable by openldap), cn=config pointed at them, and slapd listening on ldaps:/// + ldapi:/// +
# ldap://127.0.0.1/ (plain LDAP never leaves the machine). Backup first; any failure puts the old
# listeners and TLS settings back. Re-running refreshes the copies (a renewed certificate is picked up).
if [ "$LDAPS" = yes ] && ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1 \
   && [ "$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$BASE" -s base dn 2>/dev/null | grep -c ^dn:)" = 1 ]; then
  OLDCERT=$(ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=config -s base olcTLSCertificateFile | sed -n 's/^olcTLSCertificateFile: //p')
  OLDCA=$(ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=config -s base olcTLSCACertificateFile | sed -n 's/^olcTLSCACertificateFile: //p')
  KEEP_TLS=0; [ $CERT_GIVEN = 0 ] && [ -n "$OLDCERT" ] && [ -r "$OLDCERT" ] && KEEP_TLS=1
  B=/root/backups/ldap/ldaps-$(date +%Y%m%d%H%M%S); install -d -m 700 "$B"
  cp -p /etc/default/slapd "$B/"; ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=config -s base 'olcTLS*' > "$B/cn-config-tls.ldif" 2>/dev/null
  if [ $KEEP_TLS = 1 ]; then
  echo "   the directory's own certificate is kept ($OLDCERT; --cert replaces it)"
  CLIENT_CA=${OLDCA:-$OLDCERT}
  else
  [ -r "$CERT" ] && [ -r "$KEY" ] || die "LDAPS: cannot read $CERT / $KEY (or use --ldaps no)"
  CA=${CA:-$CERT}; [ -r "$CA" ] || die "LDAPS: cannot read $CA"
  [ -d /etc/ldap/tls ] && cp -a /etc/ldap/tls "$B/tls"
  install -d -o root -g openldap -m 750 /etc/ldap/tls
  install -o root -g openldap -m 644 "$CERT" /etc/ldap/tls/server.crt
  install -o root -g openldap -m 640 "$KEY"  /etc/ldap/tls/server.key
  install -o root -g openldap -m 644 "$CA"   /etc/ldap/tls/ca.crt
  ldaps_rollback() {
    echo "   LDAPS: $1 -- putting the old settings back (backup $B)"
    cp -p "$B/slapd" /etc/default/slapd; systemctl restart slapd; sleep 2
    echo "   slapd after rollback: $(systemctl is-active slapd)"; die "LDAPS set-up failed: $1"
  }
  printf 'dn: cn=config\nchangetype: modify\nreplace: olcTLSCACertificateFile\nolcTLSCACertificateFile: /etc/ldap/tls/ca.crt\n-\nreplace: olcTLSCertificateFile\nolcTLSCertificateFile: /etc/ldap/tls/server.crt\n-\nreplace: olcTLSCertificateKeyFile\nolcTLSCertificateKeyFile: /etc/ldap/tls/server.key\n' \
    | ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>"$B/tls.err" || { tail -2 "$B/tls.err"; die "LDAPS: slapd refused the certificate settings (nothing else changed)"; }
  CLIENT_CA=/etc/ldap/tls/ca.crt
  fi
  WANT='SLAPD_SERVICES="ldap://127.0.0.1/ ldaps:/// ldapi:///"'
  if ! grep -qxF "$WANT" /etc/default/slapd; then
    if grep -q '^SLAPD_SERVICES=' /etc/default/slapd; then sed -i "s#^SLAPD_SERVICES=.*#$WANT#" /etc/default/slapd; else echo "$WANT" >> /etc/default/slapd; fi
  fi
  systemctl restart slapd; sleep 2
  [ "$(systemctl is-active slapd)" = active ] || ldaps_rollback "slapd did not start"
  ss -ltn | grep -q ':636 ' || ldaps_rollback "nothing listens on port 636"
  LDAPTLS_CACERT=$CLIENT_CA ldapwhoami -x -H "ldaps://$SERVER_NAME" -D "$BIND_DN" -y <(printf %s "$BIND_PW") >/dev/null 2>&1 \
    || LDAPTLS_CACERT=$CLIENT_CA LDAPTLS_REQCERT=allow ldapwhoami -x -H "ldaps://127.0.0.1" -D "$BIND_DN" -y <(printf %s "$BIND_PW") >/dev/null 2>&1 \
    || ldaps_rollback "a sign-in over LDAPS failed"
  ss -ltn | grep -E ':389 ' | grep -vq '127.0.0.1:389' && ldaps_rollback "plain LDAP still listens beyond loopback"
  echo "   LDAPS on port 636 (certificate $( [ $KEEP_TLS = 1 ] && echo "$OLDCERT" || echo /etc/ldap/tls/server.crt)); plain LDAP only on 127.0.0.1"
  echo "   clients check the directory with: $(openssl x509 -in "$CLIENT_CA" -noout -subject 2>/dev/null)"
else
  echo "   skipped (${LDAPS/yes/directory not on this machine})"
fi

step "password policy"
# new passwords are stored as ARGON2 hashes (slapd's argon2 module); existing hashes (SSHA ...) keep working
# and are replaced as people change their passwords. Only for a directory on this machine.
ARGON2_SO=/usr/lib/ldap/argon2.so
if ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1 && [ ! -e "$ARGON2_SO" ]; then
  # slapd's own package ships the module; when it is not in place (a broken or partial slapd install) warn, try to
  # put it in place (a versioned argon2.so.* already on disk -> symlink; otherwise unpack just that file from the
  # slapd package, no maintainer scripts, no restart), and only then pause the run.
  echo "   WARNING: slapd's argon2 module ($ARGON2_SO) is missing -- trying to put it in place"
  av=$(ls /usr/lib/ldap/argon2.so.* 2>/dev/null | sort -V | tail -1 || true)
  if [ -n "$av" ]; then
    ln -sf "$(basename "$av")" "$ARGON2_SO" && echo "   linked $ARGON2_SO -> $(basename "$av")"
  else
    ad=$(mktemp -d); sv=$(dpkg-query -W -f='${Version}' slapd 2>/dev/null || true)
    ( cd "$ad" && apt-get download -qq "slapd${sv:+=$sv}" >/dev/null 2>&1 && dpkg-deb --fsys-tarfile ./slapd_*.deb 2>/dev/null \
        | tar -x --wildcards -C "$ad" './usr/lib/ldap/argon2.so*' 2>/dev/null ) || true
    if ls "$ad"/usr/lib/ldap/argon2.so* >/dev/null 2>&1; then cp -a "$ad"/usr/lib/ldap/argon2.so* /usr/lib/ldap/ && echo "   argon2 module restored from the slapd package"; fi
    rm -rf "$ad"
  fi
  if [ ! -e "$ARGON2_SO" ]; then
    echo "   WARNING: could not put $ARGON2_SO in place (try: apt-get install --reinstall slapd). Without it new passwords keep the current hash,"
    echo "            and a copy of a directory whose users have {ARGON2} hashes will not verify their passwords."
    if [ -r /dev/tty ] && [ -t 1 ]; then
      read -rp "   Continue without ARGON2? [y/N] " ans < /dev/tty
      [[ "$ans" =~ ^[Yy] ]] || { echo "   stopped: put $ARGON2_SO in place and run the installer again"; exit 1; }
    fi
  fi
fi
if ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1 && [ -f "$ARGON2_SO" ]; then
  LQ0="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; LM0="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
  if ! $LQ0 -b cn=config "(objectClass=olcModuleList)" olcModuleLoad | grep -qE '^olcModuleLoad: (\{[0-9]+\})?argon2(\.la|\.so)?$'; then
    MODL=$($LQ0 -b cn=config "(objectClass=olcModuleList)" dn | sed -n 's/^dn: //p' | head -1)
    if [ -n "$MODL" ]; then printf 'dn: %s\nchangetype: modify\nadd: olcModuleLoad\nolcModuleLoad: argon2\n' "$MODL" | $LM0 >/dev/null && echo "   module argon2 loaded"; fi
  fi
  if ! $LQ0 -b "olcDatabase={-1}frontend,cn=config" -s base olcPasswordHash | grep -q '^olcPasswordHash: {ARGON2}$'; then
    printf 'dn: olcDatabase={-1}frontend,cn=config\nchangetype: modify\nreplace: olcPasswordHash\nolcPasswordHash: {ARGON2}\n' | $LM0 >/dev/null \
      && echo "   new passwords are stored as ARGON2 hashes (existing ones keep working)" || echo "   could not set ARGON2 hashing (passwords keep the current hash)"
  else echo "   passwords: ARGON2 hashes"; fi
fi
# OpenLDAP's password policy (lockout after failed passwords, lock/unlock, expiry, minimum length, history)
# is on by default. Set up here only when the directory runs on this machine (local root over ldapi);
# an existing policy module or default policy is left as it is.
PPOLICY_DN="cn=default,ou=policies,$BASE"
LQ="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; LM="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
if $LQ -b cn=config -s base dn >/dev/null 2>&1 && [ "$($LQ -b "$BASE" -s base dn 2>/dev/null | grep -c ^dn:)" = 1 ]; then
  DB=$($LQ -b cn=config "(olcSuffix=$BASE)" dn | sed -n 's/^dn: //p' | head -1)
  if ! $LQ -b cn=config "(objectClass=olcModuleList)" olcModuleLoad | grep -qE '^olcModuleLoad: (\{[0-9]+\})?ppolicy(\.la)?$'; then
    MOD=$($LQ -b cn=config "(objectClass=olcModuleList)" dn | sed -n 's/^dn: //p' | head -1)
    printf 'dn: %s\nchangetype: modify\nadd: olcModuleLoad\nolcModuleLoad: ppolicy\n' "$MOD" | $LM >/dev/null && echo "   module ppolicy loaded"
  fi
  if $LQ -b "$DB" "(objectClass=olcPPolicyConfig)" dn | grep -q ^dn:; then
    PPOLICY_DN=$($LQ -b "$DB" "(objectClass=olcPPolicyConfig)" olcPPolicyDefault | sed -n 's/^olcPPolicyDefault: //p' | head -1)
    echo "   policy overlay already on (default policy ${PPOLICY_DN:-none})"
  else
    $LQ -b "ou=policies,$BASE" -s base dn 2>/dev/null | grep -q ^dn: || printf 'dn: ou=policies,%s\nchangetype: add\nobjectClass: organizationalUnit\nou: policies\n' "$BASE" | $LM >/dev/null
    $LQ -b "$PPOLICY_DN" -s base dn 2>/dev/null | grep -q ^dn: || $LM >/dev/null <<EOF
dn: $PPOLICY_DN
changetype: add
objectClass: pwdPolicy
objectClass: device
cn: default
description: Default password policy (ltb-toolbox-install.sh): lockout after 5 failures for 15 minutes, 12 characters, last 5 not reused, no expiry
pwdAttribute: userPassword
pwdLockout: TRUE
pwdMaxFailure: 5
pwdLockoutDuration: 900
pwdFailureCountInterval: 900
pwdMaxAge: 0
pwdInHistory: 5
pwdCheckQuality: 1
pwdMinLength: 12
EOF
    $LM >/dev/null <<EOF
dn: olcOverlay=ppolicy,$DB
changetype: add
objectClass: olcOverlayConfig
objectClass: olcPPolicyConfig
olcOverlay: ppolicy
olcPPolicyDefault: $PPOLICY_DN
olcPPolicyHashCleartext: TRUE
olcPPolicyUseLockout: TRUE
EOF
    echo "   policy overlay on, default policy $PPOLICY_DN"
  fi
  # Password quality: ppm (OpenLDAP's own module, in Ubuntu/Debian's slapd-contrib) on the default policy --
  # at least 3 of the 4 character classes, no part of the person's name, uid or mail, and the cracklib
  # dictionary check. Added once; a policy that already uses a check module is left as it is.
  if [ -n "$PPOLICY_DN" ]; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq slapd-contrib cracklib-runtime >/dev/null 2>&1 || true
    OVL=$($LQ -b "$DB" "(objectClass=olcPPolicyConfig)" dn | sed -n 's/^dn: //p' | head -1)
    AAL=/etc/apparmor.d/local/usr.sbin.slapd
    if [ -f /var/cache/cracklib/cracklib_dict.pwd ] && [ -f /etc/apparmor.d/usr.sbin.slapd ] && ! grep -qs '/var/cache/cracklib/' "$AAL"; then
      printf '# LDAP ToolBox: ppm reads the cracklib dictionary\n/var/cache/cracklib/** r,\n' >> "$AAL"
      apparmor_parser -r /etc/apparmor.d/usr.sbin.slapd 2>/dev/null && echo "   AppArmor: slapd may read the cracklib dictionary" || echo "   AppArmor profile reload failed: check $AAL"
    fi
    if [ ! -f /usr/lib/ldap/ppm.so ]; then echo "   no ppm module (slapd-contrib): password quality = length only"
    elif $LQ -b "$PPOLICY_DN" -s base pwdUseCheckModule 2>/dev/null | grep -q '^pwdUseCheckModule:'; then echo "   password quality: $PPOLICY_DN already uses a check module"
    else
      $LQ -b "$OVL" -s base olcPPolicyCheckModule | grep -q '^olcPPolicyCheckModule:' \
        || printf 'dn: %s\nchangetype: modify\nadd: olcPPolicyCheckModule\nolcPPolicyCheckModule: /usr/lib/ldap/ppm.so\n' "$OVL" | $LM >/dev/null
      CRACK=0; [ -f /var/cache/cracklib/cracklib_dict.pwd ] && CRACK=1; PE=$(mktemp)
      ARG=$(python3 -c '
import base64, sys
special = "!\"#$%&\x27()*+,-./:;<=>?@[\\]^_`{|}~"
cfg = ["minQuality 3", "checkRDN 1", "checkAttributes cn,sn,givenName,mail,uid", "forbiddenChars",
       "maxConsecutivePerClass 0", "useCracklib " + sys.argv[1], "cracklibDict /var/cache/cracklib/cracklib_dict",
       "class-upperCase ABCDEFGHIJKLMNOPQRSTUVWXYZ 0 1 0", "class-lowerCase abcdefghijklmnopqrstuvwxyz 0 1 0",
       "class-digit 0123456789 0 1 0", "class-special " + special + " 0 1 0"]
print(base64.b64encode(("\n".join(cfg) + "\n").encode()).decode())' "$CRACK")
      printf 'dn: %s\nchangetype: modify\nadd: objectClass\nobjectClass: pwdPolicyChecker\n-\nreplace: pwdUseCheckModule\npwdUseCheckModule: TRUE\n-\nreplace: pwdCheckModuleArg\npwdCheckModuleArg:: %s\n' "$PPOLICY_DN" "$ARG" \
        | $LM >/dev/null 2>"$PE" && echo "   password quality (ppm): 3 of 4 character classes, no name/uid/mail parts, dictionary check $( [ $CRACK = 1 ] && echo on || echo off)" \
        || { echo "   could not add ppm to $PPOLICY_DN: $(tail -1 "$PE")"; }
    fi
  fi
else
  if q -b "$PPOLICY_DN" -s base dn >/dev/null 2>&1; then echo "   remote directory: default policy $PPOLICY_DN found"
  else echo "   remote directory: add OpenLDAP's ppolicy module and a default policy on that server (lock, disable and expiry need it)"; PPOLICY_DN=""; fi
fi

# Directory writes: as local root over ldapi when the directory is on this machine, else as the bind account
if ldapwhoami -Q -Y EXTERNAL -H ldapi:/// >/dev/null 2>&1 && [ "$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$BASE" -s base dn 2>/dev/null | grep -c ^dn:)" = 1 ]; then
  GW=(-Q -Y EXTERNAL -H ldapi:///)
else
  GWPF=$(mktemp); chmod 600 "$GWPF"; printf %s "$BIND_PW" > "$GWPF"; trap 'rm -f "$GWPF" "${BPF:-}"' EXIT
  GW=(-x -H "$LDAP_URL" -D "$BIND_DN" -y "$GWPF")
fi

# Placeholder member: only for groupOfNames directories (set in the schema step); groupOfMembers may be empty

# High-water counters: numbers are never given out twice (cn=users / cn=groups / cn=services below
# cn=numbering,<base>), started at the highest number already in use in each block
NUMBERING_BASE="cn=numbering,$BASE"
q -b "$NUMBERING_BASE" -s base dn >/dev/null 2>&1 || printf 'dn: %s\nchangetype: add\nobjectClass: organizationalRole\ncn: numbering\ndescription: Last numbers given out (high-water counters; never lowered)\n' "$NUMBERING_BASE" | ldapmodify "${GW[@]}" >/dev/null
# counter cn=people (builds before 2026-11-24) is renamed cn=users, its number kept
q -b "cn=people,$NUMBERING_BASE" -s base dn >/dev/null 2>&1 && ! q -b "cn=users,$NUMBERING_BASE" -s base dn >/dev/null 2>&1 \
  && printf 'dn: cn=people,%s\nchangetype: modrdn\nnewrdn: cn=users\ndeleteoldrdn: 1\n' "$NUMBERING_BASE" | ldapmodify "${GW[@]}" >/dev/null && echo "   counter people renamed users"
for c in "users uidNumber $UID_MIN $UID_MAX" "groups gidNumber $GID_MIN $GID_MAX" "services uidNumber $SVC_MIN $SVC_MAX"; do
  set -- $c
  q -b "cn=$1,$NUMBERING_BASE" -s base dn >/dev/null 2>&1 && continue
  hi=$(q -b "$BASE" "($2=*)" "$2" | awk -v a="$2:" -v lo=$3 -v h=$4 '$1==a{if($2>=lo && $2<=h && $2>m)m=$2}END{print (m<lo?lo-1:m)}')
  printf 'dn: cn=%s,%s\nchangetype: add\nobjectClass: organizationalRole\nobjectClass: extensibleObject\ncn: %s\n%s: %s\ndescription: last %s number given out\n' "$1" "$NUMBERING_BASE" "$1" "$2" "$hi" "$1" \
    | ldapmodify "${GW[@]}" >/dev/null && echo "   counter $1: $hi"
done
echo "   number blocks: people $UID_MIN-$UID_MAX, groups $GID_MIN-$GID_MAX, service accounts $SVC_MIN-$SVC_MAX"
# Nobody but the bind account (and local root) may read or change the counters; when the directory runs
# on this machine a rule ahead of the others says so (an existing rule naming them is left as it is)
if [ "${GW[2]:-}" = EXTERNAL ] || [ "${GW[1]:-}" = "-Y" ]; then
  NDB=$($LQ -b cn=config "(olcSuffix=$BASE)" dn 2>/dev/null | sed -n 's/^dn: //p' | head -1)
  if [ -n "$NDB" ] && ! $LQ -b "$NDB" -s base olcAccess 2>/dev/null | grep -qi "dn.subtree=\"$NUMBERING_BASE\""; then
    printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {0}to dn.subtree="%s" by dn.exact=gidNumber=0+uidNumber=0,cn=peercred,cn=external,cn=auth manage by dn.exact="%s" write by * none\n' \
      "$NDB" "$NUMBERING_BASE" "$BIND_DN" | $LM >/dev/null && echo "   counters: only $BIND_DN may change them"
  fi
  # search size: slapd stops a search at 500 entries by default; the service account may read SIZE_LIMIT
  if [ -n "$NDB" ] && ! $LQ -b "$NDB" -s base olcLimits 2>/dev/null | grep -qi "dn.exact=\"$BIND_DN\""; then
    printf 'dn: %s\nchangetype: modify\nadd: olcLimits\nolcLimits: dn.exact="%s" size.soft=%s size.hard=%s\n' "$NDB" "$BIND_DN" "$SIZE_LIMIT" "$SIZE_LIMIT" \
      | $LM >/dev/null && echo "   searches: $BIND_DN may read up to $SIZE_LIMIT entries"
  fi
  # Administrators may change the directory with their own sign-in (e.g. Apache Directory Studio), over
  # an encrypted connection only (ssf 128: LDAPS); passwords are write-only for them (never read back).
  # Everyone else falls through to the existing rules (operators keep reading). The counters stay closed
  # (the rule above comes first).
  AOC=$(q -b "$ADMIN_GROUP" -s base objectClass | sed -n 's/^objectClass: //p' | { grep -ixE 'groupOfMembers|groupOfNames' || true; } | head -1)
  if [ -n "$NDB" ] && [ -n "$AOC" ] && ! $LQ -b "$NDB" -s base olcAccess 2>/dev/null | grep -qi "member=\"$ADMIN_GROUP\""; then
    printf 'dn: %s\nchangetype: modify\nadd: olcAccess\nolcAccess: {1}to attrs=userPassword by group/%s/member="%s" ssf=128 =w by * break\nolcAccess: {2}to * by group/%s/member="%s" ssf=128 write by * break\n' \
      "$NDB" "$AOC" "$ADMIN_GROUP" "$AOC" "$ADMIN_GROUP" | $LM >/dev/null && echo "   administrators ($ADMIN_GROUP) may change the directory over LDAPS with their own sign-in"
  fi
fi
take_number() {  # counter attribute low high: next number, the counter moved atomically (retried when raced)
  local cdn="cn=$1,$NUMBERING_BASE" attr=$2 lo=$3 hi=$4 last high next try
  for try in $(seq 1 20); do
    last=$(q -b "$cdn" -s base "$attr" | sed -n "s/^$attr: //p")
    high=$(q -b "$BASE" "($attr=*)" "$attr" | awk -v a="$attr:" -v lo=$lo -v h=$hi '$1==a{if($2>=lo && $2<=h && $2>m)m=$2}END{print (m<lo?lo-1:m)}')
    next=$(( (${last:-0} > high ? ${last:-0} : high) + 1 )); [ "$next" -le "$hi" ] || return 1
    printf 'dn: %s\nchangetype: modify\ndelete: %s\n%s: %s\n-\nadd: %s\n%s: %s\n' "$cdn" "$attr" "$attr" "$last" "$attr" "$attr" "$next" | ldapmodify "${GW[@]}" >/dev/null 2>&1 && { echo "$next"; return 0; }
    sleep 0.2
  done; return 1
}

# Standard group: staff, the group of everyone (new people join it), next to the admin group
STAFF_GROUP=""
if [ -n "$GROUP_OC" ]; then
  step "staff group"
  STAFF_GROUP="${STAFF_GROUP_ARG:-cn=staff,${ADMIN_GROUP#*,}}"
  if q -b "$STAFF_GROUP" -s base dn >/dev/null 2>&1; then echo "   $STAFF_GROUP exists"
  else
    NEXT_GID=$(take_number groups gidNumber $GID_MIN $GID_MAX)
    printf 'dn: %s\nchangetype: add\nobjectClass: top\nobjectClass: '"$GROUP_OC"'\nobjectClass: posixGroup\n'"${PLACEHOLDER:+member: $PLACEHOLDER\\n}"'cn: staff\ngidNumber: %s\ndescription: Everyone (new people join it)\n' "$STAFF_GROUP" "$NEXT_GID" \
      | ldapmodify "${GW[@]}" >/dev/null && echo "   created $STAFF_GROUP (gid $NEXT_GID)" || { echo "   could not create $STAFF_GROUP"; STAFF_GROUP=""; }
  fi
fi

# Operators (e.g. a NOC): may sign in to Service Desk; features marked "admin" stay for the admin group
OPERATOR_GROUP=""
if [ -n "$GROUP_OC" ] && [ -n "$SD_FORK" ]; then
  step "operators group"
  OPERATOR_GROUP="${OPERATOR_GROUP_ARG:-cn=operators,${ADMIN_GROUP#*,}}"
  if q -b "$OPERATOR_GROUP" -s base dn >/dev/null 2>&1; then echo "   $OPERATOR_GROUP exists"
    # the operators group carries the description "operators" unless it already has one
    q -b "$OPERATOR_GROUP" -s base description | grep -q '^description:' \
      || printf 'dn: %s\nchangetype: modify\nreplace: description\ndescription: operators\n' "$OPERATOR_GROUP" | ldapmodify "${GW[@]}" >/dev/null 2>&1
  else
    NEXT_GID=$(take_number groups gidNumber $GID_MIN $GID_MAX)
    printf 'dn: %s\nchangetype: add\nobjectClass: top\nobjectClass: '"$GROUP_OC"'\nobjectClass: posixGroup\n'"${PLACEHOLDER:+member: $PLACEHOLDER\\n}"'cn: operators\ngidNumber: %s\ndescription: operators\n' "$OPERATOR_GROUP" "$NEXT_GID" \
      | ldapmodify "${GW[@]}" >/dev/null && echo "   created $OPERATOR_GROUP (gid $NEXT_GID)" || { echo "   could not create $OPERATOR_GROUP"; OPERATOR_GROUP=""; }
  fi
fi

DISABLED_GROUP=""
if [ -n "$SD_FORK" ]; then
  step "disabled accounts"
  # stock OpenLDAP has no pwdAccountDisabled: the fork marks disabled accounts with this group (plus a
  # permanent lock). Created next to the admin group.
  DISABLED_GROUP="${DISABLED_GROUP_ARG:-cn=disabled-accounts,${ADMIN_GROUP#*,}}"
  [ -n "$GROUP_OC" ] || { echo "   needs rfc2307bis (AD-compatible groups): Disable stays off"; DISABLED_GROUP=""; }
  if [ -z "$DISABLED_GROUP" ]; then :
  elif q -b "$DISABLED_GROUP" -s base dn >/dev/null 2>&1; then echo "   $DISABLED_GROUP exists"
  else
    NEXT_GID=$(take_number groups gidNumber $GID_MIN $GID_MAX)
    printf 'dn: %s\nchangetype: add\nobjectClass: top\nobjectClass: '"$GROUP_OC"'\nobjectClass: posixGroup\n'"${PLACEHOLDER:+member: $PLACEHOLDER\\n}"'cn: disabled-accounts\ngidNumber: %s\ndescription: Accounts disabled in Service Desk (with a permanent lock)\n' "$DISABLED_GROUP" "$NEXT_GID" \
      | ldapmodify "${GW[@]}" >/dev/null && echo "   created $DISABLED_GROUP (gid $NEXT_GID)" || { echo "   could not create $DISABLED_GROUP: Disable stays off"; DISABLED_GROUP=""; }
  fi
fi

step "Linux logins"
# Every person in the user base gets a Linux (posix) login and is a member of staff: posixAccount +
# shadowAccount, the next free uidNumber in the users block, staff as primary group, /home/<uid>, /bin/bash.
# People who already have one are left as they are.
if [ -n "$STAFF_GROUP" ]; then
  STAFF_GID=$(q -b "$STAFF_GROUP" -s base gidNumber | sed -n 's/^gidNumber: //p')
  next_uid() { take_number users uidNumber $UID_MIN $UID_MAX || echo $((UID_MAX + 1)); }
  n=0
  while IFS='|' read -r pdn puid; do
    [ -n "$pdn" ] && [ -n "$puid" ] || continue
    num=$(next_uid); [ "$num" -le $UID_MAX ] || { echo "   uid range $UID_MIN-$UID_MAX full"; break; }
    printf 'dn: %s\nchangetype: modify\nadd: objectClass\nobjectClass: posixAccount\nobjectClass: shadowAccount\n-\nadd: uidNumber\nuidNumber: %s\n-\nadd: gidNumber\ngidNumber: %s\n-\nadd: homeDirectory\nhomeDirectory: /home/%s\n-\nadd: loginShell\nloginShell: /bin/bash\n' \
      "$pdn" "$num" "$STAFF_GID" "$puid" | ldapmodify "${GW[@]}" >/dev/null && { echo "   $puid: Linux login (uid $num, group ${STAFF_GROUP%%,*} $STAFF_GID)"; n=$((n+1)); }
  done < <(q -b "$USER_BASE" "(&(objectClass=inetOrgPerson)(!(objectClass=posixAccount)))" uid | awk '/^dn: /{d=substr($0,5)} /^uid: /{print d"|"$2}')
  m=0
  while IFS='|' read -r pdn puid; do
    [ -n "$pdn" ] || continue
    printf 'dn: %s\nchangetype: modify\nadd: member\nmember: %s\n-\nadd: memberUid\nmemberUid: %s\n' "$STAFF_GROUP" "$pdn" "$puid" | ldapmodify "${GW[@]}" >/dev/null 2>&1 && m=$((m+1))
  done < <(q -b "$USER_BASE" "(&(objectClass=posixAccount)(!(memberOf=$STAFF_GROUP))$( [ -n "$DISABLED_GROUP" ] && echo "(!(memberOf=$DISABLED_GROUP))"))" uid | awk '/^dn: /{d=substr($0,5)} /^uid: /{print d"|"$2}')
  echo "   every person has a Linux login and is in ${STAFF_GROUP%%,*} ($n logins added, $m added now; disabled accounts are not added)"
else
  echo "   no staff group (needs rfc2307bis): Linux logins not set up"
fi

step "departments"
# Department groups live in groups › departments; departmentNumber on each person follows their
# department memberships (the groups are the source of truth: added where missing, stale values removed)
DEPT_BASE=""
if [ -n "$GROUP_OC" ]; then
  DEPT_BASE="${DEPT_BASE_ARG:-ou=departments,${ADMIN_GROUP#*,}}"
  q -b "$DEPT_BASE" -s base dn >/dev/null 2>&1 || printf 'dn: %s\nchangetype: add\nobjectClass: organizationalUnit\nou: departments\ndescription: Department groups (members get the department name in departmentNumber)\n' "$DEPT_BASE" | ldapmodify "${GW[@]}" >/dev/null || DEPT_BASE=""
  if [ -n "$DEPT_BASE" ]; then
    python3 - "$DEPT_BASE" "$USER_BASE" "${GW[@]}" <<'PY'
import subprocess, sys
dept, users, w = sys.argv[1], sys.argv[2], sys.argv[3:]
def search(base, flt, attrs):
    out = subprocess.run(["ldapsearch", "-LLL", "-o", "ldif-wrap=no"] + w + ["-b", base, flt] + attrs, capture_output=True, text=True).stdout
    res = []
    for b in out.strip().split("\n\n"):
        if not b.startswith("dn: "): continue
        d = {"dn": b.split("\n")[0][4:]}
        for l in b.split("\n")[1:]:
            if ": " in l: k, v = l.split(": ", 1); d.setdefault(k.lower(), []).append(v)
        res.append(d)
    return res
want = {}
for g in search(dept, "(objectClass=groupOfMembers)", ["cn", "member"]):
    for m in g.get("member", []): want.setdefault(m.lower(), set()).add(g["cn"][0])
names = {n.lower() for s in want.values() for n in s} | {g["cn"][0].lower() for g in search(dept, "(objectClass=groupOfMembers)", ["cn"])}
mods = []
for p in search(users, "(objectClass=inetOrgPerson)", ["departmentNumber"]):
    have = set(p.get("departmentnumber", [])); should = want.get(p["dn"].lower(), set())
    add = sorted(should - have); rem = sorted(v for v in have - should if v.lower() in names)
    if add or rem:
        ch = "".join("add: departmentNumber\ndepartmentNumber: %s\n-\n" % v for v in add) + "".join("delete: departmentNumber\ndepartmentNumber: %s\n-\n" % v for v in rem)
        mods.append("dn: %s\nchangetype: modify\n%s" % (p["dn"], ch))
if mods: subprocess.run(["ldapmodify"] + w, input="\n".join(mods), capture_output=True, text=True)
print("   %s: %d department group(s), %d person(s) brought in step" % (dept, len(names), len(mods)))
PY
  fi
fi

step "application settings"
SMARTY=$(ls /usr/share/php/smarty4/Smarty.class.php /usr/share/php/smarty3/Smarty.class.php 2>/dev/null | head -1 || true)
[ -n "$SMARTY" ] || die "no Smarty template engine found (package smarty4 or smarty3)"
php_str() { php -r 'echo var_export($argv[1], true);' -- "$1"; }
common() { cat <<EOF
\$ldap_url = $(php_str "$LDAP_URL");
\$ldap_starttls = false;
\$ldap_binddn = $(php_str "$BIND_DN");
\$ldap_bindpw = $(php_str "$BIND_PW");
\$ldap_base = $(php_str "$BASE");
# lists show the whole directory (the packaged 100 cut "List of all accounts" short); slapd's own limit
# for the service account is raised to match on a local directory
\$ldap_size_limit = $SIZE_LIMIT;
\$ldap_group_size_limit = $SIZE_LIMIT;
EOF
}
install -d -m 755 /etc/service-desk /etc/self-service-password /etc/white-pages
{ echo "<?php"; echo "# Written by ltb-toolbox-install.sh -- edit freely; a re-run rewrites this file."; common; cat <<EOF
\$ldap_user_base = $(php_str "$USER_BASE");
\$ldap_user_filter = "(objectClass=inetOrgPerson)";
# password policy set up by the installer (lock, unlock, expiry dashboards)
\$ldap_default_ppolicy = $(php_str "$PPOLICY_DN");
# new accounts go to the people branch (the packaged default was computed from the example base)
\$create_base = \$ldap_user_base;
# Create entry: Person or Group, each in a context that already holds that type (fork; plain packages
# keep creating people in the people branch)
\$create_branch_type = $( [ -n "$SD_FORK" ] && echo '"contexts"' || echo '"base"' );
\$use_createcontext = $( [ -n "$SD_FORK" ] && echo true || echo false );
\$use_directorytree = $( [ -n "$SD_FORK" ] && echo true || echo false );
# the suite's modules on by default (each can be switched off on the Settings page)
\$use_groupmanagement = $( [ -n "$SD_FORK" ] && echo true || echo false );
\$use_deletegroup = $( [ -n "$SD_FORK" ] && [ -n "$GROUP_OC" ] && echo true || echo false );
# policy (not on the Settings page): photos are part of the account workflow -- a photo field on Create
# entry, and whoever may edit an account may change its photo
\$create_photo = $( [ -n "$SD_FORK" ] && echo true || echo false );
\$use_updatephoto = $( [ -n "$SD_FORK" ] && echo true || echo false );
\$use_showauditlog = true;
# signed in once by Apache (form login); Service Desk takes the user from the Auth-User header
\$auth_type = "header";
\$auth_header_name_user = "Auth-User";
\$header_name_audit_admin = "Auth-User";
# Logout ends the single sign-on session too (else the next page signs the person straight back in)
\$logout_link = "/sso/logout";
\$ldap_login_filter = "(&\$ldap_user_filter(uid={login})(|(memberOf=" . $(php_str "$ADMIN_GROUP") . ")$( [ -n "$OPERATOR_GROUP" ] && echo '(memberOf=" . '"$(php_str "$OPERATOR_GROUP")"' . ")' )))";
# administrators may use every feature; operators what is not marked "admin" (Settings page)
\$admin_group = $(php_str "$ADMIN_GROUP");
# the ONE operators group (--operator-group; Service Desk's Settings page may choose another until the
# installer runs again -- the command line is primary); Service Desk builds its sign-in rule from both
\$operators_group = $(php_str "$OPERATOR_GROUP");
# who may use each switchable feature: the day-to-day account work and the dashboards are open to
# administrators and operators, everything else is for administrators only (changeable on the Settings
# page; searching and viewing people are not switchable; options follow their feature and have no "who")
\$feature_roles = $( [ -n "$SD_FORK" ] && OPEN="$OPERATOR_FEATURES" php -r 'require $argv[1]; $open = preg_split("/\\s+/", trim(getenv("OPEN"))); echo "array(", implode(", ", array_map(function ($k) use ($open) { return var_export($k, true) . " => " . var_export(in_array($k, $open, true) ? "all" : "admin", true); }, array_diff(array_keys(settings_catalogue()), settings_options()))), ")";' -- "$SD_FORK/lib/settings.inc.php" || echo "array()" );
# options on by default: password history, leaked-password check (asks api.pwnedpasswords.com with the
# first 5 characters of the password's SHA-1 hash -- needs outbound HTTPS from this server), a comment
# when locking, unlocking, enabling or disabling an account; new identifiers first.last
\$use_checkpasswordhistory = true;
\$use_pwnedpasswords = true;
\$use_lockcomment = true;
\$use_unlockcomment = true;
\$use_enablecomment = true;
\$use_disablecomment = true;
\$create_identifier_format = "first.last";
\$ldap_group_base = \$ldap_base;
\$ldap_group_filter = "(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames)(objectClass=groupOfMembers)(objectClass=posixGroup))";
\$logo = "images/ltb_sd_logo.png";
# colors: /theme/theme.css serves the theme in use -- \$theme, or the one picked on the Settings page
\$custom_css = "/theme/theme.css";
\$themes = array($(for d in "$KIT_THEMES"/*/ "$THEME_DIR/"; do [ -r "$d/theme.css" ] && basename "$d"; done | sort -u | sed "s/.*/'&'/" | paste -sd, -));
\$theme = '$THEME';
# group lists: name, where the group sits, description
\$search_result_group_items = array('fullname', 'grouplocation', 'description');
# Settings page (Service Desk fork only): the admin group changes the on/off switches from the web
\$use_settings = true;
\$settings_group = $(php_str "$ADMIN_GROUP");
\$settings_file = "/var/lib/service-desk/settings.json";
# audit log (who did what), also shown to operators if use_showauditlog is switched on
\$audit_log_file = "/var/log/service-desk/audit.log";
# new groups: like the directory's own (groupOfMembers, or groupOfNames on a directory that uses those --
# hybrid rfc2307bis) + posixGroup with the next free number
\$create_group_objectclass = array('top', '$GROUP_OC', 'posixGroup');
\$create_group_gidnumber = true;
# photos up to 10 MB (PHP's upload limit raised to match in 90-ltb-toolbox.ini), scaled to 480 px
\$photo_max_bytes = 10000000;
\$use_creategroup = $( [ -n "$GROUP_OC" ] && echo true || echo false );
# numbers are never given out twice (high-water counters)
\$numbering_base = $(php_str "$NUMBERING_BASE");
# the counters are never shown in the Directory Tree (hidden by the fork whenever numbering_base is set)
# every new account gets a Linux login: next free uidNumber, primary group staff, home, shell
\$create_posix_account = $( [ -n "$STAFF_GROUP" ] && echo true || echo false );
# one list of fields for Create entry and Edit (fork): the identifier is set on creation and read-only after
\$form_items = array('identifier', 'firstname', 'lastname', 'mail', 'title', 'phone', 'mobile', 'organizationalunit', 'manager');
\$create_uidnumber_min = $UID_MIN;
\$create_uidnumber_max = $UID_MAX;
\$create_service_uidnumber_min = $SVC_MIN;
\$create_service_uidnumber_max = $SVC_MAX;
\$create_group_gidnumber_min = $GID_MIN;
\$create_group_gidnumber_max = $GID_MAX;
\$create_primary_group = $(php_str "$STAFF_GROUP");
\$create_home_pattern = "/home/%uid%";
\$create_login_shell = "/bin/bash";
# department groups: members get the department name in departmentNumber
\$department_groups_base = $(php_str "$DEPT_BASE");
# new people join the staff group (everyone)
\$create_default_groups = $( [ -n "$STAFF_GROUP" ] && echo "array($(php_str "$STAFF_GROUP"))" || echo "array()" );
# placeholder member: only where groups are groupOfNames (which must have one); groupOfMembers may be empty
\$ldap_group_placeholder_member = $(php_str "$PLACEHOLDER");
\$ldap_group_placeholder_always = $PLACEHOLDER_ALWAYS;
# Enable / Disable accounts (fork: disabled = permanent lock + member of the disabled-accounts group)
\$disabled_accounts_group = $(php_str "$DISABLED_GROUP");
\$use_enableaccount = $( [ -n "$DISABLED_GROUP" ] && echo true || echo false );
# the disabled-accounts group is add-only on its group page: anyone allowed to manage groups may add a
# member (as Disable does), but taking someone out is Enable's job (administrators only by default)
\$ldap_group_addonly = $( [ -n "$DISABLED_GROUP" ] && echo "array($(php_str "$DISABLED_GROUP"))" || echo "array()" );
\$use_disableaccount = $( [ -n "$DISABLED_GROUP" ] && echo true || echo false );
\$show_enablestatus = $( [ -n "$DISABLED_GROUP" ] && echo true || echo false );
# templates generated by the installer (menu with the LDAP ToolBox link) override the packaged ones
\$custom_tpl_dir = "../../../etc/service-desk/templates/";
EOF
} > /etc/service-desk/config.inc.local.php
{ echo "<?php"; echo "# Written by ltb-toolbox-install.sh -- edit freely; a re-run rewrites this file."; common; cat <<EOF
# the template engine this system has (the package default can name one that is not installed)
define("SMARTY", "$SMARTY");
\$ldap_filter = "(&(objectClass=inetOrgPerson)(uid={login}))";
\$who_change_password = "user";
# show the password policy rules on the change-password page, the same rules the directory enforces
# (length and history in the policy; 3 of 4 character classes and no name parts: ppm)
\$pwd_show_policy = "always";
\$pwd_min_length = 12;
\$pwd_complexity = 3;
\$pwd_forbidden_ldap_fields = array('cn', 'sn', 'givenName', 'mail', 'uid');
\$use_questions = false;
\$use_tokens = false;
\$use_sms = false;
\$custom_tpl_dir = "../../../etc/self-service-password/templates/";
# one look for every application: Service Desk's background (see /ltb-toolbox.css)
\$background_image = "";
\$custom_css = "/ltb-toolbox.css";
\$keyphrase = $(php_str "$(head -c 32 /dev/urandom | base64 | tr -d '/+=')");
EOF
} > /etc/self-service-password/config.inc.local.php
{ echo "<?php"; echo "# Written by ltb-toolbox-install.sh -- edit freely; a re-run rewrites this file."; common; cat <<EOF
\$ldap_user_base = $(php_str "$USER_BASE");
\$ldap_user_filter = "(objectClass=inetOrgPerson)";
\$ldap_group_base = \$ldap_base;
\$ldap_group_filter = "(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames)(objectClass=groupOfMembers)(objectClass=posixGroup))";
\$custom_tpl_dir = "../../../etc/white-pages/templates/";
# photos come from the directory (jpegPhoto, also set by Service Desk's create form); no local photo files
\$logout_link = "/sso/logout";
\$photo_ldap_attribute = "jpegPhoto";
\$photo_local_ldap_attribute = "";
# Department (from the department groups) on each person
\$attributes_map['department'] = array('attribute' => 'departmentnumber', 'faclass' => 'building', 'type' => 'text');
\$display_items[] = 'department';
# one look for every application: Service Desk's background (see /ltb-toolbox.css)
\$background_image = "";
\$custom_css = "/ltb-toolbox.css";
EOF
} > /etc/white-pages/config.inc.local.php
# White Pages label for the department (language override file)
grep -q "label_department" /etc/white-pages/en.inc.php 2>/dev/null || { [ -f /etc/white-pages/en.inc.php ] || echo "<?php" > /etc/white-pages/en.inc.php; echo '$messages["label_department"] = "Department";' >> /etc/white-pages/en.inc.php; }
for f in /etc/service-desk/config.inc.local.php /etc/self-service-password/config.inc.local.php /etc/white-pages/config.inc.local.php; do
  chown root:www-data "$f"; chmod 640 "$f"; php -l "$f" >/dev/null || die "$f: PHP syntax"
done

# the template caches must be writable by the web server (the packages leave some root-owned)
for d in /var/cache/service-desk /var/cache/self-service-password /var/cache/white-pages; do
  [ -d $d ] && { install -d -o www-data -g www-data -m 750 $d/templates_c $d/cache; chown -R www-data:www-data $d/templates_c $d/cache; }
done

SD_ROOT=/usr/share/service-desk
if [ -n "$SD_FORK" ]; then
  step "Service Desk fork"
  [ -f "$SD_FORK/htdocs/index.php" ] && [ -f "$SD_FORK/conf/config.inc.php" ] || die "--service-desk-fork: $SD_FORK is not a Service Desk source tree"
  SD_ROOT=/opt/ltb-toolbox/service-desk; N=$SD_ROOT.new
  rm -rf $N; install -d -m 755 /opt/ltb-toolbox; cp -a /usr/share/service-desk $N      # packaged libraries (vendor)
  if [ -n "$LTB_COMMON" ]; then
    [ -d "$LTB_COMMON/src/Ltb" ] || die "--ltb-common: $LTB_COMMON/src/Ltb not found"
    grep -q setClassMapAuthoritative $N/vendor/composer/autoload_real.php 2>/dev/null && grep -q 'setClassMapAuthoritative(true)' $N/vendor/composer/autoload_real.php \
      && die "--ltb-common: the packaged autoloader is class-map only; new classes would not load"
    cp -a "$LTB_COMMON/src/Ltb/." $N/vendor/ltb-project/ltb-common/src/Ltb/
    echo "   ltb-common: $(cd "$LTB_COMMON" && git log --oneline -1 2>/dev/null || echo "$LTB_COMMON") laid over the packaged library"
  fi
  if [ ! -f $N/vendor/ltb-project/ltb-common/src/Ltb/Numbering.php ] && grep -rqs 'Ltb\\Numbering' "$SD_FORK/lib"; then
    die "--service-desk-fork needs --ltb-common DIR (the fork uses ltb-common's directory helpers)"
  fi
  for d in htdocs lib templates lang js-templates hooks plugins; do
    [ -d "$SD_FORK/$d" ] && (cd "$SD_FORK" && find $d -type f ! -path 'htdocs/vendor/*' -print0 | xargs -0 -r cp --parents -t $N)
  done
  install -d -m 755 $N/conf
  sed -e "s#/usr/share/php/smarty3/#$(dirname "$SMARTY")/#" \
      -e 's#^\#\$smarty_compile_dir.*#$smarty_compile_dir = "/var/cache/service-desk/templates_c";#' \
      -e 's#^\#\$smarty_cache_dir.*#$smarty_cache_dir = "/var/cache/service-desk/cache";#' \
      "$SD_FORK/conf/config.inc.php" > $N/conf/config.inc.php
  ln -sfn /etc/service-desk/config.inc.local.php $N/conf/config.inc.local.php
  chown -R root:root $N; chmod -R u=rwX,go=rX $N
  rm -rf $SD_ROOT.old; [ -d $SD_ROOT ] && mv $SD_ROOT $SD_ROOT.old; mv $N $SD_ROOT; rm -rf $SD_ROOT.old
  install -d -o www-data -g www-data -m 750 /var/lib/service-desk
  php -l $SD_ROOT/conf/config.inc.php >/dev/null && (cd $SD_ROOT/htdocs && php -r 'include "../conf/config.inc.php"; echo "   fork config loads (settings page ", ($use_settings ? "on" : "off"), ")\n";')
  echo "   $(cd "$SD_FORK" && git log --oneline -1 2>/dev/null || echo "source $SD_FORK")"
fi

step "audit log"
# Service Desk records who did what; on by default, rotated monthly and kept 13 months
install -d -o www-data -g adm -m 750 /var/log/service-desk
touch /var/log/service-desk/audit.log; chown www-data:adm /var/log/service-desk/audit.log; chmod 640 /var/log/service-desk/audit.log
cat > /etc/logrotate.d/service-desk <<'EOF'
# Written by ltb-toolbox-install.sh: Service Desk audit log, monthly, kept 13 months
/var/log/service-desk/*.log {
    monthly
    rotate 13
    compress
    delaycompress
    missingok
    notifempty
    create 0640 www-data adm
    su www-data adm
}
EOF
logrotate -d /etc/logrotate.d/service-desk >/dev/null 2>&1 && echo "   /var/log/service-desk/audit.log, logrotate monthly x13 (config checked)" || die "logrotate rejects /etc/logrotate.d/service-desk"

step "LDAP ToolBox link in each application's menu"
# Each application's own installed menu.tpl, copied to its custom template directory with an
# "LDAP ToolBox" link (home page) left of the application's name. Regenerated on every run, so a
# package upgrade is picked up by re-running the installer.
# The custom template folders belong to the LDAP ToolBox: templates left there by an earlier set-up would
# override the applications' own pages, so they are moved to /root/backups/ltb-toolbox/templates-<stamp>/
TPLB=/root/backups/ltb-toolbox/templates-$(date +%Y%m%d%H%M%S)
for app in service-desk self-service-password white-pages; do
  for f in /etc/$app/templates/*; do
    [ -f "$f" ] || continue; [ "$(basename "$f")" = menu.tpl ] && grep -q 'title="LDAP ToolBox home"' "$f" && continue
    install -d -m 700 "$TPLB/$app" && mv "$f" "$TPLB/$app/" && echo "   $app: earlier template $(basename "$f") moved to $TPLB/$app/"
  done
done
LINK='<a class="navbar-brand" href="/" title="LDAP ToolBox home"><i class="fa fa-fw fa-house"></i> LDAP ToolBox</a><span class="navbar-text me-3 text-body-tertiary">|</span>'
for app in service-desk self-service-password white-pages; do
  src=/usr/share/$app/templates/menu.tpl; dst=/etc/$app/templates/menu.tpl
  [ $app = service-desk ] && src=$SD_ROOT/templates/menu.tpl
  [ -f $src ] || { echo "   $app: no menu.tpl, skipped"; continue; }
  install -d -m 755 /etc/$app/templates
  awk -v link="$LINK" '!done && /<a class="navbar-brand"/ { sub(/<a class="navbar-brand"/, link "<a class=\"navbar-brand\""); done=1 } { print }' $src > $dst.new
  # the search box on its own centred row below the navigation bar (no-op when already there)
  python3 - $dst.new <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
nav = s.find("</nav>")
m = re.search(r"\n[ \t]*(\{if \$use_quick_search\}\s*)?<form class=\"d-flex\" role=\"search\".*?</form>(\s*\{/if\})?", s, re.S)
if m and nav != -1 and m.start() < nav:
    block = m.group(0).strip("\n")
    block = block.replace('<form class="d-flex" role="search"', '<form class="d-flex justify-content-center mt-3" role="search"')
    block = block.replace('<div class="input-group">', '<div class="input-group" style="max-width:36rem">', 1)
    s = s[:m.start()] + s[m.end():]
    nav = s.find("</nav>") + len("</nav>")
    s = s[:nav] + "\n" + block + s[nav:]
    open(p, "w").write(s)
PY
  grep -q 'title="LDAP ToolBox home"' $dst.new && mv $dst.new $dst && chmod 644 $dst && echo "   $app: menu with the LDAP ToolBox link" || { rm -f $dst.new; echo "   $app: menu brand not found, left as packaged"; }
done
# every settings file written above must be valid PHP (a broken one stops the application)
for f in /etc/service-desk/config.inc.local.php /etc/self-service-password/config.inc.local.php /etc/white-pages/config.inc.local.php; do
  [ -f "$f" ] && { php -l "$f" >/dev/null 2>&1 || die "$f is not valid PHP: $(php -l "$f" 2>&1 | head -1)"; }
done
# the command line is primary for the operators group: a Settings page choice made since the last run is
# dropped, so this run's --operator-group (or its default) is the one in force
SF=/var/lib/service-desk/settings.json
if [ -f "$SF" ] && grep -q '"operators_group"' "$SF"; then
  python3 - "$SF" <<'PY'
import json, os, sys
p = sys.argv[1]; d = json.load(open(p)); old = d.pop("operators_group", None)
st = os.stat(p); tmp = p + ".ltb"; json.dump(d, open(tmp, "w"), indent=4); os.chown(tmp, st.st_uid, st.st_gid); os.chmod(tmp, 0o640); os.replace(tmp, p)
print("   operators group from the command line; the Settings choice (%s) was dropped" % (old or "none"))
PY
fi
for d in /var/cache/service-desk /var/cache/self-service-password /var/cache/white-pages; do rm -f $d/templates_c/*; done

step "web server"
a2enmod -q ssl headers rewrite setenvif proxy_fcgi auth_form session session_cookie session_crypto request authnz_ldap ldap >/dev/null
a2enconf -q php$PHPV-fpm >/dev/null
for s in service-desk self-service-password white-pages 000-default default-ssl; do a2dissite -q $s >/dev/null 2>&1 || true; done
# any other enabled site answering to this server's name would compete with the LDAP ToolBox: switched off
# (its file stays in sites-available; a2ensite brings it back)
for f in /etc/apache2/sites-enabled/*.conf; do
  [ -e "$f" ] || continue; s=$(basename "$f" .conf); [ "$s" = ltb-toolbox ] && continue
  clash=0; for nm in $SERVER_NAME $SERVER_ALIAS; do
    if grep -qiE "^\s*Server(Name|Alias)\s.*(^|\s)$nm(\s|:|$)" "$f" || grep -qiE "^\s*Server(Name|Alias)\s+$nm(:[0-9]+)?\s*$" "$f"; then clash=1; fi
  done
  if [ $clash = 1 ]; then
    a2dissite -q "$s" >/dev/null && echo "   site $s answered to $SERVER_NAME: switched off (a2ensite $s brings it back)"
  fi
done
install -d -m 750 -o root -g root /etc/ltb-toolbox
# site additions (see the README, "Adding to the web site"): read by Apache, never written or removed here
install -d -m 750 -o root -g root /etc/ltb-toolbox/apache.d
[ -s /etc/ltb-toolbox/session.key ] || head -c 48 /dev/urandom | base64 > /etc/ltb-toolbox/session.key
printf %s "$BIND_PW" > /etc/ltb-toolbox/bind.pw; chmod 600 /etc/ltb-toolbox/session.key /etc/ltb-toolbox/bind.pw
LDAP_HOSTPORT=$(echo "$LDAP_URL" | sed -E 's#^(ldaps?)://([^/]+)/?.*#\1://\2#')
cat > /etc/apache2/sites-available/ltb-toolbox.conf <<EOF
# Written by ltb-toolbox-install.sh
<VirtualHost *:80>
    ServerName $SERVER_NAME$( [ -n "$SERVER_ALIAS" ] && printf '\n    ServerAlias %s' "$SERVER_ALIAS" )
    Redirect permanent / https://$SERVER_NAME/
</VirtualHost>
<VirtualHost *:443>
    ServerName $SERVER_NAME$( [ -n "$SERVER_ALIAS" ] && printf '\n    ServerAlias %s' "$SERVER_ALIAS" )
    SSLEngine on
    SSLCertificateFile ${WEB_CERT:-$CERT}
    SSLCertificateKeyFile ${WEB_KEY:-$KEY}$( [ -n "$WEB_CHAIN" ] && printf '\n    SSLCertificateChainFile %s' "$WEB_CHAIN" )
    DocumentRoot /var/www/ltb-toolbox
    <Directory /var/www/ltb-toolbox>
        Require all granted
    </Directory>
    # upstream's own look, readable before signing in (Bootstrap and logo from the Service Desk package)
    Alias /ltb-static/vendor /usr/share/service-desk/htdocs/vendor
    Alias /ltb-static/images /usr/share/service-desk/htdocs/images
    Alias /ltb-static/css /usr/share/service-desk/htdocs/css
    <Directory /usr/share/service-desk/htdocs/vendor>
        Require all granted
    </Directory>
    <Directory /usr/share/service-desk/htdocs/images>
        Require all granted
    </Directory>
    <Directory /usr/share/service-desk/htdocs/css>
        Require all granted
    </Directory>

    # the color theme in use (Settings page choice, else the installed default), for every page
    Alias /theme/theme.css /var/www/ltb-toolbox/theme/theme.php
    Alias /servicedesk $SD_ROOT/htdocs
    Alias /password /usr/share/self-service-password/htdocs
    Alias /directory /usr/share/white-pages/htdocs
    <Directory $SD_ROOT/htdocs>
        AllowOverride None
        Require all granted
    </Directory>
    <Directory /usr/share/self-service-password/htdocs>
        AllowOverride None
        Require all granted
    </Directory>
    <Directory /usr/share/white-pages/htdocs>
        AllowOverride None
        Require all granted
    </Directory>

    # One sign-in for Service Desk and White Pages. The user name reaches the applications in the
    # Auth-User header; any copy a browser sends is replaced. Each application still applies its own rule.
    <LocationMatch "^/(servicedesk|directory|sso/(dologin|logout))">
        AuthType form
        AuthName "LDAP ToolBox"
        AuthFormProvider ldap
        AuthLDAPURL "$LDAP_HOSTPORT/$USER_BASE?uid?sub?(objectClass=inetOrgPerson)"
        AuthLDAPBindDN "$BIND_DN"
        AuthLDAPBindPassword "exec:/bin/cat /etc/ltb-toolbox/bind.pw"
        AuthFormLoginRequiredLocation "/sso/login.html"
        Session On
        SessionCookieName ltb_toolbox_session path=/;Secure;HttpOnly;SameSite=Strict
        SessionCryptoPassphraseFile /etc/ltb-toolbox/session.key
        SessionMaxAge 28800
        Require valid-user
        RequestHeader set Auth-User "expr=%{REMOTE_USER}"
    </LocationMatch>
    <Location "/sso/dologin">
        SetHandler form-login-handler
        AuthFormLoginSuccessLocation "/"
    </Location>
    <Location "/sso/logout">
        SetHandler form-logout-handler
        AuthFormLogoutLocation "/sso/login.html?out=1"
        SessionMaxAge 1
    </Location>
    <LocationMatch "^/(password|sso/login\.html|\$)">
        RequestHeader unset Auth-User
    </LocationMatch>

    # Site additions (for example a reverse proxy to another application on this server), after the
    # rules above: every /etc/ltb-toolbox/apache.d/*.conf. This installer never writes or removes them.
    IncludeOptional /etc/ltb-toolbox/apache.d/*.conf

    ErrorLog \${APACHE_LOG_DIR}/ltb-toolbox_error.log
    CustomLog \${APACHE_LOG_DIR}/ltb-toolbox_access.log combined
</VirtualHost>
EOF
# No cached sign-ins: every request is checked against the directory, so a disabled or locked person is
# refused at once (mod_ldap would otherwise keep accepting a cached password for up to 10 minutes)
cat > /etc/apache2/conf-available/ltb-toolbox-ldap.conf <<'EOF'
# Written by ltb-toolbox-install.sh
LDAPCacheEntries 0
LDAPOpCacheEntries 0
EOF
a2enconf -q ltb-toolbox-ldap >/dev/null
a2ensite -q ltb-toolbox >/dev/null

step "landing page"
install -d -m 755 /var/www/ltb-toolbox/sso
# Service Desk's background and card style, shared by White Pages and Self Service Password
cat > /var/www/ltb-toolbox/ltb-toolbox.css <<'EOF'
@import url("/theme/theme.css");
/* LDAP ToolBox: one look for every application -- Service Desk's background (service-desk.css); the
   color theme (imported above) overrides it */
html { min-height: 100%; padding-top: 20px; padding-bottom: 20px; }
html, body { background: none; }
body {
  min-height: 100%;
  background-color: #c8e41b;
  background-image: url(/ltb-static/images/ltb_tile_1080p.svg), radial-gradient(at 74.1% 25.6%, #f4fbcc 0px, transparent 50%), radial-gradient(at 3.3% 2.1%, #b7ee46 0px, transparent 50%), radial-gradient(at 38.6% 58.9%, #b7ee46 0px, transparent 50%), radial-gradient(at 78.7% 85.1%, #c8e41b 0px, transparent 50%), radial-gradient(at 3.6% 98.3%, #356f56 0px, transparent 50%);
  background-attachment: fixed;
  background-size: cover;
}
.card { background-color: rgba(255,255,255,0.9); }
EOF
cat > /var/www/ltb-toolbox/index.html <<'EOF'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>LDAP ToolBox</title>
<!-- Service Desk's own theme (Bootstrap, icons, service-desk.css with the LTB background) -->
<link rel="stylesheet" href="/ltb-static/vendor/bootstrap/css/bootstrap.min.css">
<link rel="stylesheet" href="/ltb-static/vendor/font-awesome/css/all.min.css">
<link rel="stylesheet" href="/ltb-static/css/service-desk.css">
<link rel="icon" href="/ltb-static/images/ltb_sd_icon.png">
</head>
<body>
<div class="container">
<div class="card mb-3 shadow card-success"><div class="card-body">

  <div class="mb-3">
    <nav class="navbar navbar-expand-lg bg-body-tertiary" role="navigation">
      <div class="container-fluid">
        <a class="navbar-brand" href="/"><img src="/ltb-static/images/ltb_sd_icon.png" alt="Logo" class="menu-logo img-fluid"> LDAP ToolBox</a>
        <button class="navbar-toggler" type="button" data-bs-toggle="collapse" data-bs-target="#ltbnav" aria-controls="ltbnav" aria-expanded="false" aria-label="Toggle navigation">
          <span class="navbar-toggler-icon"></span>
        </button>
        <div class="navbar-collapse collapse" id="ltbnav">
          <ul class="nav navbar-nav me-auto mb-2 mb-lg-0">
            <li class="nav-item"><a class="nav-link" href="/password/"><i class="fa fa-fw fa-key"></i> Change my password</a></li>
            <li class="nav-item"><a class="nav-link" href="/directory/"><i class="fa fa-fw fa-address-book"></i> White Pages</a></li>
            <li class="nav-item"><a class="nav-link" href="/servicedesk/"><i class="fa fa-fw fa-life-ring"></i> Service Desk</a></li>
            <li class="nav-item"><a class="nav-link" href="/sso/logout"><i class="fa fa-fw fa-sign-out"></i> Sign out</a></li>
          </ul>
        </div>
      </div>
    </nav>
  </div>

  <div class="row align-items-center">
    <div class="col-md-6 text-center"><img src="/ltb-static/images/ltb_sd_logo.png" alt="LDAP Tool Box" class="logo img-fluid" style="max-height:220px"></div>
    <div class="col-md-6">
      <div class="alert alert-success">Welcome to the LDAP ToolBox</div>
      <a href="/password/" class="btn btn-outline-primary w-100 mt-3"><i class="fa fa-fw fa-key"></i> Change my password</a>
      <a href="/directory/" class="btn btn-outline-primary w-100 mt-3"><i class="fa fa-fw fa-address-book"></i> White Pages</a>
      <a href="/servicedesk/" class="btn btn-outline-success w-100 mt-3"><i class="fa fa-fw fa-life-ring"></i> Service Desk</a>
    </div>
  </div>

</div></div>
</div>
<script src="/ltb-static/vendor/bootstrap/js/bootstrap.bundle.min.js"></script>
</body></html>
EOF
cat > /var/www/ltb-toolbox/sso/login.html <<'EOF'
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>LDAP ToolBox sign-in</title>
<link rel="stylesheet" href="/ltb-static/vendor/bootstrap/css/bootstrap.min.css">
<link rel="stylesheet" href="/ltb-static/vendor/font-awesome/css/all.min.css">
<link rel="stylesheet" href="/ltb-static/css/service-desk.css">
<link rel="icon" href="/ltb-static/images/ltb_sd_icon.png">
</head>
<body>
<div class="container" style="max-width:28rem">
  <div class="text-center"><img src="/ltb-static/images/ltb_sd_logo.png" alt="LDAP Tool Box" class="logo img-fluid" style="max-height:100px"></div>
  <form method="post" action="/sso/dologin" class="card mb-3 shadow card-success"><div class="card-body">
    <div class="alert alert-info text-center fs-5">Sign in</div>
    <div class="alert alert-success py-2 d-none" id="out"><i class="fa fa-fw fa-check"></i> You are signed out.</div>
    <div class="input-group mb-2"><span class="input-group-text"><i class="fa fa-fw fa-user"></i></span>
      <input class="form-control" id="u" name="httpd_username" placeholder="Username" autocomplete="username" required autofocus></div>
    <div class="input-group mb-3"><span class="input-group-text"><i class="fa fa-fw fa-lock"></i></span>
      <input class="form-control" id="p" name="httpd_password" type="password" placeholder="Password" autocomplete="current-password" required></div>
    <input type="hidden" name="httpd_location" id="loc" value="/">  <!-- every sign-in lands on the LDAP ToolBox page -->
    <button class="btn btn-success w-100" type="submit"><i class="fa fa-fw fa-sign-in-alt"></i> Sign in</button>
    <div class="alert alert-success py-2 d-none" id="setupdone"><i class="fa fa-fw fa-check"></i> Administrator created: sign in.</div>
    <p class="small mt-3 mb-0 d-none" id="setuplink"><i class="fa fa-fw fa-user-shield"></i> <a href="/sso/login_new.html">First-time setup</a>: create the first administrator</p>
    <p class="small text-body-secondary mt-3 mb-0">One sign-in for Service Desk and White Pages.
      Forgot or need to change your password? <a href="/password/">Change my password</a>.</p>
  </div></form>
</div>
<script>
  var q = new URLSearchParams(location.search);
  if (q.get('out')) { document.getElementById('out').classList.remove('d-none'); }
  if (q.get('setup')) { document.getElementById('setupdone').classList.remove('d-none'); }
  fetch('/sso/setup.php?status').then(function (r) { return r.json(); }).then(function (s) { if (s.open) { document.getElementById('setuplink').classList.remove('d-none'); } }).catch(function () {});
</script>
</body></html>
EOF

# first-time setup page (one-time code; see the administrator step)
install -m 644 "$(cd "$(dirname "$0")" && pwd)/web/login_new.html" /var/www/ltb-toolbox/sso/login_new.html
# Themes: every kit theme (and a --theme folder) in /var/www/ltb-toolbox/themes/<name>/; /theme/theme.css
# (theme.php) serves the one picked on Service Desk's Settings page, else --theme (default green). Every
# page loads it after the applications' own CSS: Service Desk as its custom CSS, White Pages and Self
# Service Password through /ltb-toolbox.css, the landing and sign-in pages by a link.
rm -rf /var/www/ltb-toolbox/themes /var/www/ltb-toolbox/theme; install -d -m 755 /var/www/ltb-toolbox/themes /var/www/ltb-toolbox/theme
for d in "$KIT_THEMES"/*/ "$THEME_DIR/"; do
  [ -r "$d/theme.css" ] || continue; n=$(basename "$d")
  install -d -m 755 "/var/www/ltb-toolbox/themes/$n"; install -m 644 "$d/theme.css" "/var/www/ltb-toolbox/themes/$n/theme.css"
done
cat > /var/www/ltb-toolbox/theme/theme.php <<EOF
<?php
# Written by ltb-toolbox-install.sh: the color theme in use -- Service Desk's Settings choice, else '$THEME'
\$name = '$THEME';
\$s = @json_decode((string) @file_get_contents('/var/lib/service-desk/settings.json'), true);
if (is_array(\$s) and is_string(\$s['theme'] ?? null)) { \$name = \$s['theme']; }
\$dir = dirname(__DIR__) . '/themes';
if (!preg_match('/^[a-z0-9_-]+\$/', \$name) or !is_readable("\$dir/\$name/theme.css")) { \$name = '$THEME'; }
header('Content-Type: text/css; charset=utf-8');
header('Cache-Control: no-cache');
readfile("\$dir/\$name/theme.css");
EOF
chmod 644 /var/www/ltb-toolbox/theme/theme.php
for f in /var/www/ltb-toolbox/index.html /var/www/ltb-toolbox/sso/login.html /var/www/ltb-toolbox/sso/login_new.html; do
  grep -q '/theme/theme.css' "$f" || sed -i 's#\(<link rel="stylesheet" href="/ltb-static/css/service-desk.css">\)#\1\n<link rel="stylesheet" href="/theme/theme.css">#' "$f"
done
echo "   themes: $(ls /var/www/ltb-toolbox/themes | tr '\n' ' ')-- in use: $THEME (Service Desk Settings > Dashboards picks another)"
install -m 644 "$(cd "$(dirname "$0")" && pwd)/web/setup.php" /var/www/ltb-toolbox/sso/setup.php
install -m 644 "$(cd "$(dirname "$0")" && pwd)/web/numbering.inc.php" /var/www/ltb-toolbox/sso/numbering.inc.php
install -d -o www-data -g www-data -m 700 /var/lib/ltb-toolbox

step "check"
apache2ctl configtest 2>&1 | tail -1
# photos: phone pictures are several MB; they are scaled down to 480 px before saving, so accept up to 10 MB
printf '; Written by ltb-toolbox-install.sh: photo uploads up to 10 MB (scaled down before saving)\nupload_max_filesize = 12M\npost_max_size = 16M\n' > /etc/php/$PHPV/fpm/conf.d/90-ltb-toolbox.ini
systemctl restart php$PHPV-fpm apache2
for p in / /sso/login.html /password/ /servicedesk/ /directory/ /ltb-static/images/ltb_sd_logo.png; do
  printf "   %-34s %s\n" "$p" "$(curl -sk -o /dev/null -w '%{http_code}' --resolve "$SERVER_NAME:443:127.0.0.1" "https://$SERVER_NAME$p")"
done
step "service account rights"
# READ-ONLY: on the directory's own server (local root), slapacl checks that the service account (--bind-dn)
# may do what the switched-on features write. Each missing right is a WARNING line; a right granted as add
# only (e.g. =arscxd) where adding is what the feature does (new people, groups, members) is an INFO line;
# access rules are never changed by this check (the step above only adds what is absent). A directory on another server is not checked (slapacl needs its configuration and data).
# Entries that do not exist yet (a new person, group or container) are checked with slapacl -u (no data
# opened): a rule that grants the service account its rights through a group shows as missing there.
if [ "${GW[2]:-}" != EXTERNAL ]; then
  echo "   not checked: the directory is on another server -- check there that $BIND_DN may write what the features need"
elif ! command -v slapacl >/dev/null 2>&1; then
  echo "   not checked: slapacl not found on this machine"
else
  SLAPCONF=(-F /etc/ldap/slapd.d); [ -d /etc/ldap/slapd.d ] || SLAPCONF=(-f /etc/ldap/slapd.conf)
  RU=(); SLAPU=$(ps -o user= -C slapd 2>/dev/null | head -1 || true)
  [ -n "$SLAPU" ] && [ "$SLAPU" != root ] && command -v runuser >/dev/null 2>&1 && RU=(runuser -u "$SLAPU" --)   # no root-owned files in the database folder
  RIGHTS_MISSING=0
  slapacl_run() { "${RU[@]}" slapacl "${SLAPCONF[@]}" "$@" 2>&1; }
  allowed() { echo "$1" | grep -qixF "$2 access to $3: ALLOWED"; }   # OUTPUT LEVEL ATTR
  # need WHAT [-u] DN ATTR/LEVEL...: a WARNING when slapacl does not answer ALLOWED for every one
  need() {
    local what=$1 u=() dn out a miss=""; shift
    [ "$1" = -u ] && { u=(-u); shift; }
    dn=$1; shift
    if ! out=$(slapacl_run "${u[@]}" -D "$BIND_DN" -b "$dn" "$@"); then
      echo "   WARNING: could not check that $BIND_DN may $what ($dn): $(echo "$out" | { grep -v '^authcDN' || true; } | tail -1)"
      RIGHTS_MISSING=$((RIGHTS_MISSING + 1)); return 0
    fi
    for a in "$@"; do allowed "$out" "${a#*/}" "${a%%/*}" || miss="$miss ${a%%/*}(${a#*/})"; done
    if [ -n "$miss" ]; then echo "   WARNING: $BIND_DN may not $what -- missing on $dn:$miss"; RIGHTS_MISSING=$((RIGHTS_MISSING + 1)); fi
    return 0
  }
  # need_add WHAT WORKS [-u] DN ATTR...: where ADDING is what the feature does (a new entry, a new member).
  # Not even add -> WARNING; add without write (e.g. =arscxd: add, no delete) -> an INFO line saying what
  # works (WORKS, e.g. "adding members") and that removing / changing does not; write -> nothing.
  need_add() {
    local what=$1 works=$2 u=() dn out a args=() miss="" only=""; shift 2
    [ "$1" = -u ] && { u=(-u); shift; }
    dn=$1; shift
    for a in "$@"; do args+=("$a/add" "$a/write"); done
    if ! out=$(slapacl_run "${u[@]}" -D "$BIND_DN" -b "$dn" "${args[@]}"); then
      echo "   WARNING: could not check that $BIND_DN may $what ($dn): $(echo "$out" | { grep -v '^authcDN' || true; } | tail -1)"
      RIGHTS_MISSING=$((RIGHTS_MISSING + 1)); return 0
    fi
    for a in "$@"; do
      if allowed "$out" write "$a"; then :
      elif allowed "$out" add "$a"; then only="$only $a"
      else miss="$miss $a(add)"; fi
    done
    if [ -n "$miss" ]; then echo "   WARNING: $BIND_DN may not $what -- missing on $dn:$miss"; RIGHTS_MISSING=$((RIGHTS_MISSING + 1))
    elif [ -n "$only" ]; then echo "   INFO: $BIND_DN may $what (add only: $works works, removing/changing does not) -- add only on $dn:$only"; fi
    return 0
  }
  # a configured group the service account cannot find or read: its feature cannot work either (no silent skip)
  readable() {
    q -b "$2" -s base 1.1 >/dev/null 2>&1 && return 0
    echo "   WARNING: $BIND_DN cannot read $2 (not found, or no right to read it) -- $1 cannot work"
    RIGHTS_MISSING=$((RIGHTS_MISSING + 1)); return 1
  }
  exists() { q -b "$1" -s base 1.1 >/dev/null 2>&1; }
  # Service Desk's own rights on people and containers, added to the directory's access rules WHEN ABSENT (never
  # changed or removed; a right already granted, however it was written, is left alone). Needs the Service Desk
  # fork (the features that use them) and slapd on this machine. Each rule is placed in FRONT of the existing
  # ones (an older add-only rule naming the account, e.g. =arscxd, would otherwise answer first) and ends in
  # "by * break", so nobody else's access changes. A rollback copy of olcAccess goes to /root/backups/ltb-toolbox-acl/.
  #   people (one level under $USER_BASE): the identity attributes, then the edit-form attributes (photo, department,
  #   title, phones, manager, ou, start/end dates, and the other fields the form saves: business category, employee
  #   number/type, fax, address, o, secretary); containers (ou) under $USER_BASE and the service-account
  #   branch: create, edit, move, delete; children of the suffix root (a container at the top).
  if [ -n "$SD_FORK" ]; then
    SVC_BASE="${BIND_DN#*,}"; ACL_DB=$($LQ -b cn=config "(olcSuffix=$BASE)" dn 2>/dev/null | sed -n 's/^dn: //p' | head -1)
    ACL_NOW=$($LQ -b "$ACL_DB" -s base olcAccess 2>/dev/null || true)
    ACL_N=0; ACL_LDIF=""; ACL_SAID=""
    acl_rule() { ACL_LDIF="${ACL_LDIF}olcAccess: {$ACL_N}to $1 by dn.exact=\"$BIND_DN\" write by * break"$'\n'; ACL_N=$((ACL_N+1)); ACL_SAID="$ACL_SAID; $2"; }
    ACL_CORE="entry objectClass uid cn sn givenName displayName mail uidNumber gidNumber homeDirectory"
    ACL_EXTRA="jpegPhoto departmentNumber title telephoneNumber mobile manager ou pwdStartTime pwdEndTime"
    # the rest of what the edit form saves in the same change (one denied attribute rejects the whole save)
    ACL_FORM="businessCategory employeeNumber employeeType facsimileTelephoneNumber postalAddress street postalCode l st o secretary"
    ACL_OC="entry objectClass ou description businessCategory"
    probe() {  # DN ATTR...: does the account have write on every attribute of an entry that does not exist yet (slapacl -u)?
      local dn=$1 a args=() out; shift
      for a in "$@"; do args+=("$a/write"); done
      out=$(slapacl_run -u -D "$BIND_DN" -b "$dn" "${args[@]}") || return 1
      for a in "$@"; do allowed "$out" write "$a" || return 1; done
    }
    PROBE_P="uid=ltb-rights-check,$USER_BASE"
    probe "$PROBE_P" $ACL_CORE  || acl_rule "dn.one=\"$USER_BASE\" attrs=${ACL_CORE// /,}" "people: edit, rename, delete"
    probe "$PROBE_P" $ACL_EXTRA || acl_rule "dn.one=\"$USER_BASE\" attrs=${ACL_EXTRA// /,}" "people: photo, department, phones, dates"
    probe "$PROBE_P" $ACL_FORM  || acl_rule "dn.one=\"$USER_BASE\" attrs=${ACL_FORM// /,}" "people: other edit-form attributes"
    # containers: slapacl cannot test a filter on an entry that does not exist, so the rule's own text is looked for
    for b in "$SVC_BASE" "$USER_BASE"; do
      probe "ou=ltb-rights-check,$b" $ACL_OC && continue
      echo "$ACL_NOW" | grep -iF "dn.one=\"$b\" filter=(objectClass=organizationalUnit)" | grep -qiF "dn.exact=\"$BIND_DN\" write" \
        || acl_rule "dn.one=\"$b\" filter=(objectClass=organizationalUnit) attrs=${ACL_OC// /,}" "containers under $b"
    done
    probe "$BASE" children || acl_rule "dn.exact=\"$BASE\" attrs=children" "children of $BASE"   # a container at the top
    if [ "$ACL_N" -gt 0 ] && [ -n "$ACL_DB" ]; then
      install -d -m 700 /root/backups/ltb-toolbox-acl
      ACL_BK=/root/backups/ltb-toolbox-acl/olcAccess-before-install-$(date +%Y%m%d-%H%M%S).ldif
      { printf 'dn: %s\nchangetype: modify\nreplace: olcAccess\n' "$ACL_DB"; echo "$ACL_NOW" | grep '^olcAccess: '; } > "$ACL_BK"; chmod 600 "$ACL_BK"
      if { printf 'dn: %s\nchangetype: modify\nadd: olcAccess\n%s' "$ACL_DB" "$ACL_LDIF"; } | $LM >/dev/null 2>&1; then
        echo "   $BIND_DN: access rules added ($ACL_N)${ACL_SAID} -- rollback copy $ACL_BK"
      else
        echo "   WARNING: could not add the access rules Service Desk needs ($ACL_N) -- nothing changed; add them by hand ($ACL_BK holds the current rules)"
        RIGHTS_MISSING=$((RIGHTS_MISSING + 1))
      fi
    fi
  fi
  # the member attributes to check on a group: member, and memberUid where the group is also a posixGroup
  members() { echo member; ldapsearch "${GW[@]}" -LLL -b "$1" -s base "(objectClass=posixGroup)" 1.1 2>/dev/null | grep -q '^dn:' && echo memberUid; return 0; }
  # a person to test the account work on (the first one found; a size-limit stop is expected)
  P1=$(q -z 1 -b "$USER_BASE" "(objectClass=inetOrgPerson)" 1.1 2>/dev/null | sed -n 's/^dn: //p' | head -1 || true)
  GB="${ADMIN_GROUP#*,}"
  if [ -n "$P1" ]; then
    need "reset passwords, lock / unlock and edit people" "$P1" userPassword/write mail/write ${PPOLICY_DN:+pwdAccountLockedTime/write pwdReset/write}
  else echo "   no person in $USER_BASE yet: people's rights not checked"; fi
  need_add "add people (Create entry)" "adding people" "$USER_BASE" children
  need_add "add people (Create entry)" "creating people" -u "uid=ltb-rights-check,$USER_BASE" entry objectClass uid userPassword
  if [ -n "$SD_FORK" ]; then
    [ -n "$P1" ] && need "rename, move, delete people and set photos, departments and Linux logins" "$P1" entry/write jpegPhoto/write departmentNumber/write uidNumber/write gidNumber/write
    # Disable puts the account into the disabled-accounts group, Enable takes it out: write (add AND delete)
    # on member, and on memberUid where that group is also a Linux group
    if [ -n "$DISABLED_GROUP" ] && readable "Disable / Enable" "$DISABLED_GROUP"; then
      mapfile -t M < <(members "$DISABLED_GROUP"); need "Disable / Enable accounts (the disabled-accounts group)" "$DISABLED_GROUP" "${M[@]/%//write}"
    fi
    # administrators (setup page), new people join staff, operators (Settings): membership is written by Service Desk
    for g in "$ADMIN_GROUP" "$STAFF_GROUP" "$OPERATOR_GROUP"; do
      [ -n "$g" ] && readable "changing its members" "$g" || continue
      mapfile -t M < <(members "$g"); need_add "change group members" "adding members" "$g" "${M[@]}"
    done
    if [ -n "$GROUP_OC" ]; then
      need_add "add and delete groups in the group branch" "adding groups" "$GB" children
      need_add "add and delete groups in the group branch" "creating groups" -u "cn=ltb-rights-check,$GB" entry objectClass cn member gidNumber description
    fi
    need_add "add and delete containers in the group branch" "creating containers" -u "ou=ltb-rights-check,$GB" entry objectClass ou description businessCategory
    [ -n "$DEPT_BASE" ] && exists "$DEPT_BASE" && need_add "add department groups" "adding department groups" "$DEPT_BASE" children
    # number counters: a number is taken by changing the counter's value
    for c in "users uidNumber" "services uidNumber" "groups gidNumber"; do
      read -r cn ca <<< "$c"; exists "cn=$cn,$NUMBERING_BASE" && need "take $cn numbers (counter)" "cn=$cn,$NUMBERING_BASE" "$ca/write"
    done
  fi
  [ "$RIGHTS_MISSING" = 0 ] && echo "   $BIND_DN has every right the switched-on features need" \
    || echo "   $RIGHTS_MISSING WARNING(s) above: the features named fail until the directory's access rules grant them (nothing was changed)"
fi
step "administrator"
# the one-time utility that creates the first administrator, with what it needs to know
install -d -m 750 /etc/ltb-toolbox
cat > /etc/ltb-toolbox/toolbox.conf <<EOF
# Written by ltb-toolbox-install.sh (read by ltb-toolbox-admin)
LDAP_URL='$LDAP_URL'
BIND_DN='$BIND_DN'
BASE='$BASE'
USER_BASE='$USER_BASE'
ADMIN_GROUP='$ADMIN_GROUP'
STAFF_GROUP='$STAFF_GROUP'
UID_MIN=$UID_MIN
UID_MAX=$UID_MAX
NUMBERING_BASE='$NUMBERING_BASE'
SERVER_NAME='$SERVER_NAME'
GID_MIN=$GID_MIN
GID_MAX=$GID_MAX
SVC_MIN=$SVC_MIN
SVC_MAX=$SVC_MAX
DEPT_BASE='$DEPT_BASE'
DISABLED_GROUP='$DISABLED_GROUP'
EOF
chmod 640 /etc/ltb-toolbox/toolbox.conf
install -m 750 -o root -g root "$(cd "$(dirname "$0")" && pwd)/ltb-toolbox-admin" /usr/local/sbin/ltb-toolbox-admin
# directory consistency check (changes made outside Service Desk, e.g. Directory Studio): nightly repair
install -m 750 -o root -g root "$(cd "$(dirname "$0")" && pwd)/ltb-toolbox-check" /usr/local/sbin/ltb-toolbox-check
cat > /etc/systemd/system/ltb-toolbox-check.service <<EOF
[Unit]
Description=LDAP ToolBox directory consistency check (repairs memberships, reports the rest)
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ltb-toolbox-check --repair
EOF
cat > /etc/systemd/system/ltb-toolbox-check.timer <<EOF
[Unit]
Description=Nightly LDAP ToolBox directory consistency check
[Timer]
OnCalendar=*-*-* 02:30:00
RandomizedDelaySec=15m
Persistent=true
[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload; systemctl enable --now ltb-toolbox-check.timer >/dev/null 2>&1 && echo "   nightly check: ltb-toolbox-check.timer (02:30)"
# backup and restore of the directory (data, configuration, settings): nightly, kept 14 days
for t in ltb-toolbox-backup ltb-toolbox-restore; do install -m 750 -o root -g root "$(cd "$(dirname "$0")" && pwd)/$t" /usr/local/sbin/$t; done
if ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=config -s base dn >/dev/null 2>&1; then
  cat > /etc/systemd/system/ltb-toolbox-backup.service <<EOF
[Unit]
Description=LDAP ToolBox backup (directory data, configuration, settings)
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ltb-toolbox-backup --keep 14
EOF
  cat > /etc/systemd/system/ltb-toolbox-backup.timer <<EOF
[Unit]
Description=Nightly LDAP ToolBox backup
[Timer]
OnCalendar=*-*-* 01:45:00
RandomizedDelaySec=10m
Persistent=true
[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload; systemctl enable --now ltb-toolbox-backup.timer >/dev/null 2>&1 && echo "   nightly backup: ltb-toolbox-backup.timer (01:45, kept 14 days in /var/backups/ltb-toolbox)"
fi
# plugins (plugins/<name>/install.sh in this kit): each installs its own parts and hooks. A plugin's
# uninstall.sh is kept in /usr/local/lib/ltb-toolbox/plugins/<name>/, so a later kit without that plugin
# takes it away again. Hooks: /usr/local/lib/ltb-toolbox/hooks/<event>.d/<plugin> (executables):
#   admin-added.d          after an administrator was added (ltb-toolbox-admin, the setup page); argument: DN
#   admin-removed.d        before ltb-toolbox-admin removes a temporary administrator; argument: DN
#   check-skip-branches.d  prints branch DNs a plugin manages: the nightly check leaves their accounts' locks
#                          alone and does not count their numbers against the counters
HOOKS=/usr/local/lib/ltb-toolbox/hooks; PLUGDIR=/usr/local/lib/ltb-toolbox/plugins
install -d -m 755 $HOOKS $HOOKS/admin-added.d $HOOKS/admin-removed.d $HOOKS/check-skip-branches.d $PLUGDIR
KIT_PLUGINS="$(cd "$(dirname "$0")" && pwd)/plugins"
for d in $PLUGDIR/*/; do
  [ -d "$d" ] || continue; n=$(basename "$d"); [ -f "$KIT_PLUGINS/$n/install.sh" ] && continue
  step "plugin $n (not in this kit: removed)"
  [ -x "$d/uninstall.sh" ] && LTB_HOOKS=$HOOKS bash "$d/uninstall.sh" 2>&1 | sed 's/^/   /' || true
  rm -rf "$d"
done
for h in $HOOKS/*.d/*; do [ -e "$h" ] || continue; [ -f "$KIT_PLUGINS/$(basename "$h")/install.sh" ] || rm -f "$h"; done
for pi in "$KIT_PLUGINS"/*/install.sh; do
  [ -f "$pi" ] || continue
  n=$(basename "$(dirname "$pi")"); step "plugin $n"
  if ! LTB_SD_ROOT=$SD_ROOT LTB_BASE=$BASE LTB_HOOKS=$HOOKS bash "$pi" ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} 2>&1 | sed 's/^/   /'; then
    echo "   plugin $n: FAILED (see above)"
  fi
  install -d -m 755 "$PLUGDIR/$n"; rm -f "$PLUGDIR/$n/uninstall.sh"
  [ -f "$(dirname "$pi")/uninstall.sh" ] && install -m 755 "$(dirname "$pi")/uninstall.sh" "$PLUGDIR/$n/uninstall.sh"
done
if [ -n "$FIRST_ADMIN" ]; then
  args=(--name "$FIRST_ADMIN" --recover); [ -n "$FIRST_ADMIN_PW_FILE" ] && args+=(--password-file "$FIRST_ADMIN_PW_FILE")
  /usr/local/sbin/ltb-toolbox-admin "${args[@]}" | sed 's/^/   /'
fi
if [ -z "$(q -b "$ADMIN_GROUP" -s base member | sed -n 's/^member: //p')" ]; then
  if [ -r /dev/tty ] && [ -t 1 ]; then
    read -rp "   No administrator yet. Create one now? [Y/n] " ans < /dev/tty
    [[ "$ans" =~ ^[Nn] ]] || /usr/local/sbin/ltb-toolbox-admin
  fi
  if ! q -b "$ADMIN_GROUP" -s base member | grep -q '^member:'; then
    # one-time setup code for the web page /sso/login_new.html: 24 hours, used up on success
    CODE=$(head -c 30 /dev/urandom | base64 | tr -dc 'A-HJ-NP-Z2-9' | head -c 20 | sed -E 's/(.{5})/\1-/g; s/-$//')
    umask 077; printf '%s\n' "$CODE" > /etc/ltb-toolbox/setup-code
    printf '{"hash":"%s","expires":%s,"attempts":0}' "$(printf %s "$CODE" | tr -d '-' | sha256sum | cut -c1-64)" "$(( $(date +%s) + 86400 ))" > /var/lib/ltb-toolbox/setup.json
    chown www-data:www-data /var/lib/ltb-toolbox/setup.json; chmod 600 /var/lib/ltb-toolbox/setup.json; umask 022
    echo "   No administrator yet. Either:"
    echo "     - open https://$SERVER_NAME/sso/login_new.html and use the setup code in /etc/ltb-toolbox/setup-code (24 hours, once)"
    echo "     - or run  sudo ltb-toolbox-admin  on this server"
  fi
else
  rm -f /var/lib/ltb-toolbox/setup.json /etc/ltb-toolbox/setup-code    # setup closed: an administrator exists
  echo "   administrators: $(q -b "$ADMIN_GROUP" -s base member | grep -vix "member: ${PLACEHOLDER:-(none)}" | sed -n 's/^member: [A-Za-z]*=\([^,]*\),.*/\1/p' | tr '\n' ' ')"
fi
echo "   addresses (landing page lists them too):"
printf "     %-38s %s\n" "https://$SERVER_NAME/" "LDAP ToolBox landing page" \
  "https://$SERVER_NAME/servicedesk/" "Service Desk (administrators and operators)" \
  "https://$SERVER_NAME/directory/" "White Pages (people directory)" \
  "https://$SERVER_NAME/password/" "Self Service Password (open to everyone)"
echo "done: https://$SERVER_NAME/"
