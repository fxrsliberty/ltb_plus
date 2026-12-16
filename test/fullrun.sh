#!/bin/bash
# full validation: install the full kit, every suite (core + plugin), then the separation check
set -u
K=/root/ltb-test; B=dc=example,dc=com; cd $K
echo "START $(date -u +%FT%TZ)"
bash $K/ltb-toolbox-install.sh --bind-dn cn=servicedesk,ou=services,$B --bind-pw-file $K/servicedesk.pw --admin-group cn=admins,ou=groups,$B --service-desk-fork $K/sd-fork --ltb-common $K/ltb-common </dev/null > /tmp/ltb-test.log 2>&1 && echo "install OK" || echo "install FAILED rc=$?"
grep -E 'WARNING' /tmp/ltb-test.log | sed 's/^/  install: /'
for t in $K/test_*.sh; do echo "$(basename $t): $(timeout 600 bash $t > /tmp/out_$(basename $t .sh).log 2>&1; grep -E '^RESULT|FAIL' /tmp/out_$(basename $t .sh).log | tr '\n' ' ')"; done
echo "WITH_PLUGINS_DONE $(date -u +%FT%TZ)"
bash $K/run_without_plugins.sh
echo "ALL_DONE $(date -u +%FT%TZ)"
