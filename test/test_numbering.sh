#!/bin/bash
# High-water counters: numbers never given out twice, also after a delete and under parallel creates.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; N="cn=numbering,$B"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c
cleanup(){ trap "/usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1" RETURN; printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  for d in $($Q -b $B "(|(cn=zz-num*)(uid=zz.num*)(givenName=Numtest))" dn | sed -n 's/^dn: //p'); do
    for g in $($Q -b $B "(member=$d)" dn | sed -n 's/^dn: //p'); do printf 'dn: %s\nchangetype: modify\ndelete: member\nmember: %s\n' "$g" "$d" | $M >/dev/null 2>&1; done
    ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done; rm -rf $W; }
trap cleanup EXIT
cnt(){ $Q -b "cn=$1,$N" -s base $2 | sed -n "s/^$2: //p"; }
hg=$($Q -b $B "(gidNumber=*)" gidNumber | awk '/^gidNumber:/{if($2>=2000000&&$2<=2999999&&$2>m)m=$2}END{print m}')
[ -n "$(cnt groups gidNumber)" ] && [ "$(cnt groups gidNumber)" -ge "$hg" ] && [ -n "$(cnt users uidNumber)" ] && [ -n "$(cnt services uidNumber)" ] && t "counters exist (groups at or above the highest in use)" ok || t "counters" no "groups $(cnt groups gidNumber) vs $hg"
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=welcome"
mkg(){ curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=creategroup" --data-urlencode action=creategroup --data-urlencode "name=$1" --data-urlencode "branch=ou=groups,$B"; $Q -b "cn=$1,ou=groups,$B" -s base gidNumber | sed -n 's/^gidNumber: //p'; }
g1=$(mkg zz-num-a); ldapdelete -Q -Y EXTERNAL -H ldapi:/// "cn=zz-num-a,ou=groups,$B"; g2=$(mkg zz-num-b)
[ -n "$g1" ] && [ -n "$g2" ] && [ "$g2" -gt "$g1" ] && t "group number not reused after a delete ($g1 deleted, next $g2)" ok || t "group reuse" no "$g1 -> $g2"
mkp(){ curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=create" --data-urlencode action=createentry --data-urlencode "create_branch=ou=users,$B" --data-urlencode firstname0=Numtest --data-urlencode "lastname0=$1" --data-urlencode "identifier0=zz.num$1" --data-urlencode "mail0=zz.num$1@example.com"; $Q -b ou=users,$B "(&(givenName=Numtest)(sn=$1))" uidNumber | sed -n 's/^uidNumber: //p'; }
X=$$; u1=$(mkp One$X); d=$($Q -b ou=users,$B "(&(givenName=Numtest)(sn=One$X))" dn | sed -n 's/^dn: //p'); ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d"; u2=$(mkp Two$X)
[ -n "$u1" ] && [ -n "$u2" ] && [ "$u2" -gt "$u1" ] && t "person number not reused after a delete ($u1 deleted, next $u2)" ok || t "uid reuse" no "$u1 -> $u2"
for i in 1 2 3 4 5; do ( mkg zz-num-p$i > $W/g$i ) & done; wait
n=$(cat $W/g? | sort -u | grep -c .); [ "$n" = 5 ] && t "5 groups created at the same moment got 5 different numbers" ok || t "parallel" no "$(cat $W/g? | tr '\n' ' ')"
echo "RESULT: $pass passed, $fail failed"
