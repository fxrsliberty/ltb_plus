#!/bin/bash
# the test machine: only AD-compatible groups (groupOfMembers + posixGroup). Working groups are recreated with
# the same members; sample groupOfNames / groupOfUniqueNames groups and the nobody entry are dropped.
set -u; B=dc=example,dc=com; NB="cn=nobody,$B"
Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
bk=/root/backups/ldap; install -d -m 700 $bk; slapcat -n1 -o ldif-wrap=no > $bk/before-compliant-groups-$(date +%Y%m%d%H%M%S).ldif && echo "backup taken"
next_gid(){ $Q -b $B "(gidNumber=*)" gidNumber | awk '/^gidNumber:/{if($2>m && $2<60000)m=$2}END{print m+1}'; }
recreate(){ # $1 dn
  local dn=$1 cn desc members gid
  cn=$($Q -b "$dn" -s base cn | sed -n 's/^cn: //p' | head -1); desc=$($Q -b "$dn" -s base description | sed -n 's/^description: //p' | head -1)
  members=$($Q -b "$dn" -s base member uniqueMember | sed -nE 's/^(member|uniqueMember): //p' | grep -vi "^$NB$" | grep -vi "^$dn$")
  gid=$($Q -b "$dn" -s base gidNumber | sed -n 's/^gidNumber: //p'); [ -n "$gid" ] || gid=$(next_gid)
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$dn" || return 1
  { printf 'dn: %s\nchangetype: add\nobjectClass: top\nobjectClass: groupOfMembers\nobjectClass: posixGroup\ncn: %s\ngidNumber: %s\n' "$dn" "$cn" "$gid"
    [ -n "$desc" ] && printf 'description: %s\n' "$desc"
    for m in $members; do printf 'member: %s\n' "$m"; u=$($Q -b "$m" -s base uid 2>/dev/null | sed -n 's/^uid: //p'); [ -n "$u" ] && printf 'memberUid: %s\n' "$u"; done
  } | $M >/dev/null && echo "recreated $dn (gid $gid, $(echo "$members" | grep -c .) members)"
}
for g in "cn=admins,ou=groups,$B" "cn=disabled-accounts,ou=groups,$B"; do recreate "$g"; done
for dn in $($Q -b $B "(&(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames))(!(objectClass=groupOfMembers)))" dn | sed -n 's/^dn: //p'); do
  ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$dn" && echo "dropped $dn"
done
for dn in $($Q -b $B "(|(member=$NB)(uniqueMember=$NB))" dn | sed -n 's/^dn: //p'); do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$dn" "$NB" | $M >/dev/null 2>&1; done
ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$NB" && echo "dropped $NB"
echo "groups now:"; $Q -b $B "(|(objectClass=groupOfNames)(objectClass=groupOfUniqueNames)(objectClass=groupOfMembers)(objectClass=posixGroup))" objectClass | awk '/^dn: /{if(d)print d" ["c"]"; d=$2; c=""} /^objectClass: /{if($2!="top")c=c" "$2} END{print d" ["c"]"}' | sed 's/,dc=example,dc=com//'
echo "admins members: $($Q -b cn=admins,ou=groups,$B -s base member | grep -c ^member:); jdoe memberOf admins: $($Q -b uid=jdoe,ou=users,$B -s base memberOf | grep -ci 'cn=admins')"
