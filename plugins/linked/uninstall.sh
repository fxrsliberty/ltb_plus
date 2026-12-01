#!/bin/bash
# Linked accounts plugin: removed by ltb-toolbox-install.sh when a later kit no longer has the plugin.
# Takes away the engine, its timer, the sudo rule and the hooks. The directory is not touched: zones'
# accounts and groups stay, and so does the zone list (a kit with the plugin again picks it up).
systemctl disable --now ltb-toolbox-linked.timer >/dev/null 2>&1 || true
rm -f /etc/systemd/system/ltb-toolbox-linked.service /etc/systemd/system/ltb-toolbox-linked.timer; systemctl daemon-reload
rm -f /usr/local/sbin/ltb-toolbox-linked /etc/sudoers.d/ltb-toolbox-linked
HOOKS=${LTB_HOOKS:-/usr/local/lib/ltb-toolbox/hooks}; rm -f "$HOOKS/admin-added.d/linked" "$HOOKS/check-skip-branches.d/linked" "$HOOKS/admin-removed.d/linked"
echo "linked accounts plugin removed (engine, timer, sudo rule, hooks); accounts in the directory are left as they are"
