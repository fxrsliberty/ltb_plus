#!/bin/bash
# Linked accounts plugin: installed by ltb-toolbox-install.sh (plugins step), after Service Desk.
# Installs the engine (ltb-toolbox-linked), its nightly sync timer (02:40), the one sudo rule the web server
# needs (the "must differ from the main password" check) and two hooks (first administrator -> sync; the
# nightly check leaves the twins' locks alone). Zones are added on Service Desk's Settings > Linked accounts.
# option: --linked-accounts FILE|none  a JSON list of zones to add (scripted rebuilds; zones already there are
#                                     kept); none removes every zone (their accounts are closed, not deleted)
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); LIST=""
while [ $# -gt 0 ]; do case "$1" in --linked-accounts) LIST="${2:-}"; shift 2 ;; *) shift ;; esac; done
HOOKS=${LTB_HOOKS:-/usr/local/lib/ltb-toolbox/hooks}
[ -f "${LTB_SD_ROOT:-/opt/ltb-toolbox/service-desk}/plugins/linked/lib.php" ] || { echo "Service Desk has no linked accounts plugin (needs the fork): skipped"; exit 0; }
install -m 755 -o root -g root "$HERE/ltb-toolbox-linked" /usr/local/sbin/ltb-toolbox-linked
# the web server may run exactly these engine commands as root (the engine checks every argument): the "must
# differ from the main password" check, and the page's changes -- zones (add, remove, bring in step) and a
# person's own twin (password, read on stdin; unlock). Nothing else (no import, remove-all, forget).
E=/usr/local/sbin/ltb-toolbox-linked
cat > /etc/sudoers.d/ltb-toolbox-linked.new <<EOS
# Written by the LDAP ToolBox linked accounts plugin: Service Desk's page asks the engine (root) to make its changes
Cmnd_Alias LTB_LINKED = $E same *, $E sync, $E sync *, $E add, $E add --adopt, $E remove *, $E setpw *, $E unlock *
www-data ALL=(root) NOPASSWD: LTB_LINKED
EOS
chmod 440 /etc/sudoers.d/ltb-toolbox-linked.new
if visudo -cqf /etc/sudoers.d/ltb-toolbox-linked.new; then mv /etc/sudoers.d/ltb-toolbox-linked.new /etc/sudoers.d/ltb-toolbox-linked; echo "sudo rule: Service Desk may run the engine's page commands as root"
else rm -f /etc/sudoers.d/ltb-toolbox-linked.new; echo "sudo rule refused by visudo: the page cannot change linked accounts"; fi
printf '[Unit]\nDescription=LDAP ToolBox linked accounts sync\n[Service]\nType=oneshot\nExecStart=/usr/local/sbin/ltb-toolbox-linked sync\n' > /etc/systemd/system/ltb-toolbox-linked.service
printf '[Unit]\nDescription=LDAP ToolBox linked accounts sync, nightly\n[Timer]\nOnCalendar=*-*-* 02:40:00\nRandomizedDelaySec=10m\nPersistent=true\n[Install]\nWantedBy=timers.target\n' > /etc/systemd/system/ltb-toolbox-linked.timer
systemctl daemon-reload; systemctl enable --now ltb-toolbox-linked.timer >/dev/null 2>&1 && echo "nightly sync: ltb-toolbox-linked.timer (02:40)"
install -d -m 755 "$HOOKS/admin-added.d" "$HOOKS/check-skip-branches.d"
printf '#!/bin/sh\n# linked accounts: a new administrator gets their accounts at once (root, or the web server through the sudo rule)\nif [ "$(id -u)" = 0 ]; then exec /usr/local/sbin/ltb-toolbox-linked sync; else exec sudo -n /usr/local/sbin/ltb-toolbox-linked sync; fi\n' > "$HOOKS/admin-added.d/linked"
printf '#!/bin/sh\n# linked accounts: the twins carry their own permanent locks\nexec /usr/local/sbin/ltb-toolbox-linked branches\n' > "$HOOKS/check-skip-branches.d/linked"
install -d -m 755 "$HOOKS/admin-removed.d"
printf '#!/bin/sh\n# linked accounts: a temporary administrator being removed takes its accounts along\nexec /usr/local/sbin/ltb-toolbox-linked forget "$1"\n' > "$HOOKS/admin-removed.d/linked"
chmod 755 "$HOOKS/admin-added.d/linked" "$HOOKS/check-skip-branches.d/linked" "$HOOKS/admin-removed.d/linked"
rc=0
# zones kept by installers before the Settings page (/etc/ltb-toolbox/linked.json) move to the zone list once
OLD=/etc/ltb-toolbox/linked.json
if [ -f "$OLD" ]; then
  echo "zones from $OLD:"; if /usr/local/sbin/ltb-toolbox-linked import "$OLD" | sed 's/^/  /'; then rm -f "$OLD"; echo "  moved to the zone list ($OLD removed)"; else rc=1; fi
fi
if [ "$LIST" = none ]; then
  /usr/local/sbin/ltb-toolbox-linked remove-all || rc=1
elif [ -n "$LIST" ]; then
  [ -r "$LIST" ] || { echo "--linked-accounts: cannot read $LIST"; exit 1; }
  /usr/local/sbin/ltb-toolbox-linked import "$LIST" || rc=1
fi
n=$(/usr/local/sbin/ltb-toolbox-linked list | grep -c .)
if [ "$n" = 0 ]; then echo "no zones (Service Desk > Settings > Linked accounts adds them)"
else echo "zones: $(/usr/local/sbin/ltb-toolbox-linked list | cut -f1 | tr '\n' ' ')-- sync now:"; /usr/local/sbin/ltb-toolbox-linked sync | sed 's/^/  /' || rc=1; fi
exit $rc
