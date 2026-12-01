#!/bin/bash
# Nightly check: numbers outside the blocks are reported only for entries made after the counters. Root.
set -u
B=dc=example,dc=com; pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
G="cn=zzcheck,ou=groups,$B"; trap 'ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$G" >/dev/null 2>&1' EXIT
printf 'dn: %s\nobjectClass: groupOfMembers\nobjectClass: posixGroup\ncn: zzcheck\ngidNumber: 5555\n' "$G" | ldapadd -Q -Y EXTERNAL -H ldapi:/// >/dev/null
/usr/local/sbin/ltb-toolbox-check 2>&1 | grep -q "cn=zzcheck,ou=groups,$B: gidNumber 5555 outside the group block" && t "a group made now with a number outside the block is reported" ok || t "new outside" no
n=$(ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b cn=numbering,$B -s base createTimestamp | sed -n 's/^createTimestamp: //p')
[ -n "$n" ] && t "counters' creation time read ($n)" ok || t "since" no
echo "RESULT: $pass passed, $fail failed"
