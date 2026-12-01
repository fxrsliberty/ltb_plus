#!/bin/bash
# Separation check (run as root on the test machine, from /root/ltb-test): install a copy of the kit with
# every plugin taken out, prove nothing of the plugins is left (engine files, hooks, Service Desk plugins
# folder), run every core suite, then install the full kit again. Accounts a plugin made stay in the
# directory and may show in the nightly check's report: run it on a directory without them.
set -u
K=/root/ltb-test; N=/root/ltb-noplug; B=dc=example,dc=com
inst(){ bash $1/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file $1/servicedesk.pw --admin-group cn=admins,ou=groups,$B --service-desk-fork $1/sd-fork --ltb-common $1/ltb-common </dev/null > /tmp/$(basename $1).log 2>&1; }
plugin_tests=$(for p in $K/plugins/*/test/*.sh; do [ -f "$p" ] && basename "$p"; done)
rm -rf $N; cp -a $K $N; rm -rf $N/plugins/* $N/sd-fork/plugins/*; for f in $plugin_tests; do rm -f $N/$f; done
sed -i "s#$K#$N#g" $N/*.sh
inst $N || { echo "RESULT: install without plugins FAILED (/tmp/ltb-noplug.log)"; exit 1; }
left=$( { ls -A /usr/local/lib/ltb-toolbox/plugins; find /usr/local/lib/ltb-toolbox/hooks -type f; ls -A /opt/ltb-toolbox/service-desk/plugins 2>/dev/null; } | tr '\n' ' ')
[ -z "${left// /}" ] && echo "  PASS nothing of the plugins left" || echo "  FAIL left behind: $left"
for t in $N/test_*.sh; do echo "$(basename $t): $(timeout 300 bash $t 2>&1 | grep -E '^RESULT|FAIL' | tr '\n' ' ')"; done
inst $K && echo "full kit installed again" || echo "FAILED to install the full kit again (/tmp/ltb-test.log)"
