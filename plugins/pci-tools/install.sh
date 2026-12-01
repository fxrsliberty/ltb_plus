#!/bin/bash
# pci-tools plugin (optional): PCI DSS tools for the directory
# servers, installed by ltb-toolbox-install.sh (plugins step):
#   ltb-svcaccount-review  service account review report (7.2.5.1 / 8.6.3)
#   ltb-svcpasswd          set or rotate a service account's password, shown once (8.6.2 / 8.6.3)
#   ltb-ldap-snapshot      git snapshots of the directory in /root/backups/ldap-git (an existing one is kept)
#   last-bind tracking         olcLastBind TRUE + olcLastBindPrecision 3600 on the directory's database:
#                              pwdLastSuccess = last use, at most hourly (8.2.6; the review's "last used")
# Earlier hand-installed copies in /usr/local/sbin (same names) are replaced in place. No timers.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); LIB=/usr/local/lib/ltb-toolbox/plugins/pci-tools
BASE=$(sed -n "s/^BASE='\{0,1\}\([^']*\)'\{0,1\}$/\1/p" /etc/ltb-toolbox/toolbox.conf 2>/dev/null | head -1)
[ -n "$BASE" ] || { echo "no BASE in /etc/ltb-toolbox/toolbox.conf: skipped"; exit 1; }
install -d -m 755 "$LIB"; install -m 644 "$HERE/pci_conf.py" "$LIB/pci_conf.py"
for t in ltb-svcaccount-review:755 ltb-svcpasswd:755 ltb-ldap-snapshot:750; do
  n=${t%%:*}; m=${t##*:}
  if [ -f /usr/local/sbin/$n ] && ! cmp -s "$HERE/$n" /usr/local/sbin/$n; then w="replaced the earlier copy"; elif [ -f /usr/local/sbin/$n ]; then w="unchanged"; else w="installed"; fi
  install -m $m -o root -g root "$HERE/$n" /usr/local/sbin/$n && echo "$n: $w"
done
if [ -d /root/backups/ldap-git/.git ]; then echo "snapshot repository /root/backups/ldap-git kept ($(git -C /root/backups/ldap-git rev-list --count HEAD 2>/dev/null) commits)"
else echo "snapshot repository: made at the first ltb-ldap-snapshot"; fi
# last-bind tracking on the database holding BASE (directory on this server only)
L="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
db=$($L -b cn=config "(olcSuffix=$BASE)" dn 2>/dev/null | sed -n 's/^dn: //p' | head -1)
if [ -z "$db" ]; then echo "last-bind tracking: no database for $BASE on this server (skipped)"; exit 0; fi
cur=$($L -b "$db" -s base olcLastBind olcLastBindPrecision)
if echo "$cur" | grep -qx 'olcLastBind: TRUE' && echo "$cur" | grep -qx 'olcLastBindPrecision: 3600'; then echo "last-bind tracking: on (hourly)"
elif printf 'dn: %s\nchangetype: modify\nreplace: olcLastBind\nolcLastBind: TRUE\n-\nreplace: olcLastBindPrecision\nolcLastBindPrecision: 3600\n' "$db" | ldapmodify -Q -Y EXTERNAL -H ldapi:/// >/dev/null; then
  echo "last-bind tracking: switched on (pwdLastSuccess, at most hourly)"
else echo "last-bind tracking: could not be switched on"; exit 1; fi
