#!/bin/bash
# LDAP ToolBox: upgrade a local OpenLDAP from the stock "nis" schema (RFC 2307) to rfc2307bis.
#
#   ltb-toolbox-schema.sh check     what the directory uses now, and what an upgrade would change
#   ltb-toolbox-schema.sh upgrade   back up, convert, test-load in a scratch copy, then swap (slapd is
#                                   stopped only for the swap); any failure restores the old directory
#
# Run as root on the directory server. The rfc2307bis definitions come from schema/rfc2307bis.ldif
# next to this script. With rfc2307bis, posixGroup is an add-on class, so a group can be both a
# membership group and a Linux group; groupOfMembers is a group whose member is optional (like an
# Active Directory group). Conversion: every posixGroup that has no group class of its own becomes
# groupOfMembers + posixGroup, with member DNs for its memberUid names (memberUid is kept).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); SCHEMA=$HERE/schema/rfc2307bis.ldif
MODE=${1:-check}
Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
die() { echo "ltb-toolbox-schema: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"
$Q -b cn=config -s base dn >/dev/null 2>&1 || die "no local OpenLDAP (cn=config over ldapi as root)"
[ -s "$SCHEMA" ] || die "missing $SCHEMA"

schemas=$($Q -b cn=schema,cn=config -s one cn | sed -n 's/^cn: //p')
if echo "$schemas" | grep -qE '^\{[0-9]+\}rfc2307bis$'; then echo "schema: rfc2307bis already"; exit 0; fi
NIS=$(echo "$schemas" | grep -E '^\{[0-9]+\}nis$' | head -1)
[ -n "$NIS" ] || die "neither nis nor rfc2307bis loaded: nothing to upgrade"
IDX=${NIS%%\}*}; IDX=${IDX#\{}

# databases with data (suffix + directory): number, suffix, directory
mapfile -t DBS < <($Q -b cn=config "(&(olcSuffix=*)(olcDbDirectory=*))" olcDatabase olcSuffix olcDbDirectory \
  | awk 'function out(){ if (n!="") print n"|"s"|"d; n=""; s=""; d="" }
         /^dn: /{out()} /^olcDatabase: /{n=$2; sub(/^\{/,"",n); sub(/\}.*/,"",n)}
         /^olcSuffix: /{s=substr($0,12)} /^olcDbDirectory: /{d=substr($0,17)} END{out()}')
[ ${#DBS[@]} -gt 0 ] || die "no databases found"

W=/root/tmp/ltb-schema; rm -rf $W; install -d -m 700 $W
convert() {   # $1 in, $2 out: standalone posixGroups -> + groupOfMembers + member from memberUid
python3 - "$1" "$2" <<'PY'
import sys, re
src, dst = sys.argv[1:]
blocks = [b for b in open(src).read().split("\n\n") if b.strip()]
uid2dn = {}
for b in blocks:
    lines = b.split("\n"); dn = lines[0][4:]
    for l in lines:
        if l.lower().startswith("uid: "): uid2dn[l[5:].strip().lower()] = dn
GROUPS = {"groupofnames", "groupofuniquenames", "groupofmembers"}
out, conv = [], []
for b in blocks:
    lines = b.split("\n")
    oc = {l.split(":", 1)[1].strip().lower() for l in lines if l.lower().startswith("objectclass:")}
    if "posixgroup" in oc and not (oc & GROUPS):
        uids = [l.split(":", 1)[1].strip() for l in lines if l.lower().startswith("memberuid:")]
        members = [uid2dn[u.lower()] for u in uids if u.lower() in uid2dn]
        i = max(k for k, l in enumerate(lines) if l.lower().startswith("objectclass:"))
        lines.insert(i + 1, "objectClass: groupOfMembers")
        # slapcat records the structural class; posixGroup is no longer one
        lines = ["structuralObjectClass: groupOfMembers" if l.lower().startswith("structuralobjectclass:") else l for l in lines]
        lines += ["member: " + m for m in members]
        conv.append("%s (%d member%s from memberUid%s)" % (lines[0][4:], len(members), "" if len(members) == 1 else "s",
                    "" if len(members) == len(uids) else ", %d not found" % (len(uids) - len(members))))
    out.append("\n".join(lines))
open(dst, "w").write("\n\n".join(out) + "\n\n")
for c in conv: print("   convert " + c)
print("   %d group(s) to convert" % len(conv))
PY
}

echo "schema: nis ({$IDX}) -- an upgrade puts rfc2307bis in its place"
for d in "${DBS[@]}"; do
  n=${d%%|*}; rest=${d#*|}; suffix=${rest%%|*}
  slapcat -n "$n" -o ldif-wrap=no > $W/db$n.ldif 2>/dev/null || die "slapcat -n $n failed"
  echo " database $n ($suffix): $(grep -c '^dn:' $W/db$n.ldif) entries"
  convert $W/db$n.ldif $W/db$n.new.ldif || die "conversion failed for database $n"
done
if [ "$MODE" = check ]; then rm -rf $W; exit 0; fi
[ "$MODE" = upgrade ] || die "usage: $0 check|upgrade"

# new configuration: the nis entry replaced by rfc2307bis at the same position
slapcat -n0 -o ldif-wrap=no > $W/config.ldif || die "slapcat -n0 failed"
python3 - $W/config.ldif "$SCHEMA" "$IDX" $W/config.new.ldif <<'PY' || die "building the new configuration failed"
import sys
cfg, schema, idx, out = sys.argv[1:]
blocks = open(cfg).read().strip("\n").split("\n\n")
new = [l for l in open(schema).read().splitlines() if l and not l.startswith("#")]
new = "\n".join(new).replace("dn: cn=rfc2307bis,", "dn: cn={%s}rfc2307bis," % idx, 1).replace("\ncn: rfc2307bis", "\ncn: {%s}rfc2307bis" % idx, 1)
res, done = [], 0
for b in blocks:
    if b.startswith("dn: cn={%s}nis,cn=schema,cn=config" % idx): res.append(new); done += 1
    else: res.append(b)
assert done == 1, "nis entry not found exactly once"
open(out, "w").write("\n\n".join(res) + "\n\n")
PY

# test-load everything in a scratch copy (live slapd untouched)
install -d -m 700 $W/cfg
slapadd -n0 -F $W/cfg -l $W/config.new.ldif >/dev/null 2>$W/err0 || { tail -3 $W/err0; die "the new configuration does not load"; }
for d in "${DBS[@]}"; do
  n=${d%%|*}; dir=${d##*|}; install -d -m 700 $W/data$n
  f=$(grep -l "^olcDbDirectory: $dir$" "$W/cfg/cn=config/"olcDatabase=*.ldif | head -1)
  sed -i "s#^olcDbDirectory: .*#olcDbDirectory: $W/data$n#" "$f"
done
for d in "${DBS[@]}"; do
  n=${d%%|*}
  slapadd -n "$n" -F $W/cfg -q -l $W/db$n.new.ldif >/dev/null 2>$W/err$n || { tail -3 $W/err$n; die "database $n does not load under rfc2307bis (nothing changed)"; }
  [ "$(slapcat -n "$n" -F $W/cfg 2>/dev/null | grep -c '^dn:')" = "$(grep -c '^dn:' $W/db$n.new.ldif)" ] || die "database $n: entry count differs after the test load (nothing changed)"
done
echo " test load: OK"

# swap
B=/root/backups/ldap/rfc2307bis-upgrade-$(date +%Y%m%d%H%M%S); install -d -m 700 $B
cp -p $W/config.ldif $W/db*.ldif $B/
CFG=/etc/ldap/slapd.d
rollback() {
  echo " ROLLING BACK: $1"; systemctl stop slapd
  rm -rf $CFG; cp -a $B/slapd.d $CFG
  for d in "${DBS[@]}"; do dir=${d##*|}; n=${d%%|*}; rm -rf "$dir"; cp -a $B/data$n "$dir"; done
  systemctl start slapd; sleep 2; echo " slapd after rollback: $(systemctl is-active slapd)"; exit 1
}
t0=$(date +%s)
systemctl stop slapd || die "could not stop slapd"
cp -a $CFG $B/slapd.d
for d in "${DBS[@]}"; do dir=${d##*|}; n=${d%%|*}; cp -a "$dir" $B/data$n; done
rm -rf $CFG; install -d -o openldap -g openldap -m 750 $CFG
slapadd -n0 -F $CFG -l $W/config.new.ldif >/dev/null 2>$W/swap0 || rollback "configuration load"
for d in "${DBS[@]}"; do
  n=${d%%|*}; dir=${d##*|}
  find "$dir" -mindepth 1 -maxdepth 1 -name '*.mdb' -delete
  slapadd -n "$n" -F $CFG -q -l $W/db$n.new.ldif >/dev/null 2>$W/swap$n || rollback "database $n load"
done
chown -R openldap:openldap $CFG; for d in "${DBS[@]}"; do chown -R openldap:openldap "${d##*|}"; done
systemctl start slapd; sleep 2
[ "$(systemctl is-active slapd)" = active ] || rollback "slapd did not start"
for d in "${DBS[@]}"; do
  n=${d%%|*}; rest=${d#*|}; suffix=${rest%%|*}
  got=$($Q -b "$suffix" dn 2>/dev/null | grep -c '^dn:'); want=$(grep -c '^dn:' $W/db$n.new.ldif)
  [ "$got" = "$want" ] || rollback "database $n: $got entries after the swap, expected $want"
done
echo " upgraded: slapd stopped for $(( $(date +%s) - t0 )) s; backup in $B"
rm -rf $W
