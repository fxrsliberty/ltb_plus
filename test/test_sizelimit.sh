#!/bin/bash
# Size limits: lists are not cut at 100 (applications) or 500 (slapd, for the service account). Run as root.
set -u
B=dc=example,dc=com; pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
for f in /etc/service-desk/config.inc.local.php /etc/white-pages/config.inc.local.php; do
  grep -q '^\$ldap_size_limit = 10000;' $f && t "$(basename $(dirname $f)): ldap_size_limit 10000" ok || t "$f size limit" no
done
grep -q '^\$ldap_group_size_limit = 10000;' /etc/service-desk/config.inc.local.php && t "service-desk: group lists 10000" ok || t "group size" no
php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $ldap_size_limit, " ", $ldap_group_size_limit;' 2>/dev/null | grep -qx "10000 10000" && t "Service Desk's effective limits are 10000" ok || t "effective" no
BD=$(sed -n 's/^\$ldap_binddn = .\(.*\).;$/\1/p' /etc/service-desk/config.inc.local.php)
ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:/// -b cn=config "(olcSuffix=$B)" olcLimits | grep -q "dn.exact=\"$BD\" size.soft=10000 size.hard=10000" && t "slapd: the service account may read 10000 entries" ok || t "olcLimits" no
echo "RESULT: $pass passed, $fail failed"
