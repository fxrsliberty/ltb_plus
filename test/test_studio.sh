#!/bin/bash
# Directory Studio-style access (q518): administrators write over LDAPS with their own sign-in, operators
# only read, counters closed to both; ltb-toolbox-check repairs what a direct change leaves out of step.
# Run as root on the server (after the installer).
set -u
B=dc=example,dc=com; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
export LDAPTLS_CACERT=/etc/ldap/tls/ca.crt LDAPTLS_REQCERT=allow
S=ldaps://127.0.0.1; P=ldap://127.0.0.1
W=$(mktemp -d); trap 'for u in alice bill.noc; do printf "dn: uid=%s,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" $u '$B' | '"$M"' >/dev/null 2>&1; done; printf "dn: cn=operators,ou=groups,%s\nchangetype: modify\ndelete: member\nmember: uid=carol,ou=users,%s\n" '$B' '$B' | '"$M"' >/dev/null 2>&1; /usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1; rm -rf $W' EXIT
for u in alice bill.noc; do pw="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; printf %s "$pw" > $W/$u; chmod 600 $W/$u
  printf 'dn: uid=%s,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $u $B "$(slappasswd -s "$pw")" | $M >/dev/null; done
as(){ local u=$1 url=$2; shift 2; "$@" -x -H "$url" -D "uid=$u,ou=users,$B" -y $W/$u; }
G="cn=operators,ou=groups,$B"; ADD="dn: $G\nchangetype: modify\nadd: member\nmember: uid=carol,ou=users,$B\n"; DEL="dn: $G\nchangetype: modify\ndelete: member\nmember: uid=carol,ou=users,$B\n"

/usr/local/sbin/ltb-toolbox-check >/dev/null 2>&1 && t "check: directory in step before the test" ok || t "check: in step before" no "$(/usr/local/sbin/ltb-toolbox-check 2>&1 | head -3)"
printf "$ADD" | as alice $P ldapmodify >/dev/null 2>&1 && t "admin over plain LDAP refused" no || t "admin over plain LDAP refused (encryption required)" ok
printf "$ADD" | as bill.noc $S ldapmodify >/dev/null 2>&1 && t "operator change refused" no || t "operator change over LDAPS refused (read-only)" ok
as bill.noc $S ldapsearch -LLL -b "uid=alice,ou=users,$B" -s base cn | grep -q '^cn:' && t "operator can read over LDAPS" ok || t "operator read" no
printf "$ADD" | as alice $S ldapmodify >/dev/null 2>&1 && t "admin adds a member over LDAPS (as Directory Studio would)" ok || t "admin write over LDAPS" no
as alice $S ldapsearch -LLL -b "uid=bob,ou=users,$B" -s base userPassword | grep -qi '^userPassword:' && t "admin cannot read password hashes" no || t "admin cannot read password hashes" ok
as alice $S ldapsearch -LLL -b "cn=numbering,$B" dn 2>/dev/null | grep -q '^dn:' && t "admin cannot see the counters" no || t "admin cannot see the counters" ok
printf 'dn: cn=users,cn=numbering,%s\nchangetype: modify\nreplace: uidNumber\nuidNumber: 1\n' $B | as alice $S ldapmodify >/dev/null 2>&1 && t "admin cannot change a counter" no || t "admin cannot change a counter" ok
out=$(/usr/local/sbin/ltb-toolbox-check 2>&1); rc=$?
[ $rc = 1 ] && echo "$out" | grep -q "operators.*+carol" && t "check reports the Linux list out of step (+carol)" ok || t "check report" no "$out"
/usr/local/sbin/ltb-toolbox-check --repair | grep -q "repaired: .*operators" && ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$G" -s base memberUid | grep -qx "memberUid: carol" && t "repair adds carol to the Linux list" ok || t "repair add" no
printf "$DEL" | as alice $S ldapmodify >/dev/null 2>&1; /usr/local/sbin/ltb-toolbox-check --repair >/dev/null
ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:/// -b "$G" -s base memberUid | grep -qx "memberUid: carol" && t "repair removes carol after the member is removed" no || t "repair removes carol after the member is removed" ok
/usr/local/sbin/ltb-toolbox-check >/dev/null 2>&1 && t "check: in step again" ok || t "in step again" no
systemctl is-enabled ltb-toolbox-check.timer >/dev/null 2>&1 && t "nightly check timer enabled" ok || t "timer" no
echo "RESULT: $pass passed, $fail failed"
