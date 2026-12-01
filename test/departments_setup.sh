#!/bin/bash
# the test machine: remove the empty sample department branches; department groups engineering and sales.
set -u; B=dc=example,dc=com; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
for dn in "ou=groups,ou=engineering,ou=departments,$B" "ou=groups,ou=sales,ou=departments,$B" "ou=engineering,ou=departments,$B" "ou=sales,ou=departments,$B" "ou=departments,$B"; do
  [ "$($Q -b "$dn" -s one dn 2>/dev/null | grep -c ^dn:)" = 0 ] && ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$dn" 2>/dev/null && echo "removed $dn"
done
D="ou=departments,ou=groups,$B"
$Q -b "$D" -s base dn >/dev/null 2>&1 || printf 'dn: %s\nchangetype: add\nobjectClass: organizationalUnit\nou: departments\ndescription: Department groups\n' "$D" | $M >/dev/null && echo "container $D"
gid(){ $Q -b $B "(gidNumber=*)" gidNumber | awk '/^gidNumber:/{if($2>m && $2<60000)m=$2}END{print m+1}'; }
mk(){ local cn=$1 desc=$2; shift 2; $Q -b "cn=$cn,$D" -s base dn >/dev/null 2>&1 && return
  { printf 'dn: cn=%s,%s\nchangetype: add\nobjectClass: top\nobjectClass: groupOfMembers\nobjectClass: posixGroup\ncn: %s\ngidNumber: %s\ndescription: %s\n' $cn "$D" $cn "$(gid)" "$desc"
    for u in "$@"; do printf 'member: uid=%s,ou=users,%s\nmemberUid: %s\n' $u $B $u; done; } | $M >/dev/null && echo "group cn=$cn,$D ($*)"; }
mk engineering "Engineering department" carol dave
mk sales "Sales department" erin frank
