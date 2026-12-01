#!/bin/bash
# pci-tools plugin: the tools installed in place (and again: unchanged / an earlier copy replaced), last-bind
# tracking on, the service account review (flags), ltb-svcpasswd on a test service account (the password
# is never printed here: it goes to a root-only file and is only used to sign in), ltb-ldap-snapshot
# (commit, log, diff without hashes, repository kept). Run as root on the test machine.
set -u
B=dc=example,dc=com; SB=ou=services,$B
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
W=$(mktemp -d); chmod 700 $W; KIT=$(dirname "$(readlink -f "$0")"); PI=$KIT/plugins/pci-tools/install.sh
T1="cn=svcpcitest,$SB"; T2="cn=svcpcinoown,$SB"; T3="cn=svcpcigone,$SB"; R=/root/backups/ldap-git
cleanup(){ for d in "$T1" "$T2" "$T3"; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" 2>/dev/null; done; rm -rf $W; }
trap cleanup EXIT
add(){ printf 'dn: %s\nchangetype: add\nobjectClass: inetOrgPerson\ncn: %s\nsn: %s\n%b' "$1" "$2" "$2" "$3" | $M >/dev/null; }
add "$T1" svcpcitest "description: test service account (pci-tools test)\nmanager: uid=alice,ou=users,$B\n"
add "$T2" svcpcinoown ""
add "$T3" svcpcigone "description: owner gone\nmanager: uid=nobody-here,ou=users,$B\n"

# installed in place; again -> unchanged; an earlier hand-installed copy -> replaced
p=$(stat -c '%a' /usr/local/sbin/ltb-svcaccount-review /usr/local/sbin/ltb-svcpasswd /usr/local/sbin/ltb-ldap-snapshot | tr '\n' ' ')
[ "$p" = "755 755 750 " ] && t "tools installed (755 / 755 / 750)" ok || t "installed" no "$p"
printf '#!/bin/sh\necho old copy\n' > /usr/local/sbin/ltb-svcpasswd
o=$(bash $PI 2>&1); echo "$o" | grep -q 'ltb-svcpasswd: replaced the earlier copy' && echo "$o" | grep -q 'ltb-svcaccount-review: unchanged' && cmp -s $KIT/plugins/pci-tools/ltb-svcpasswd /usr/local/sbin/ltb-svcpasswd && t "install again: earlier copy replaced in place, others unchanged" ok || t "reinstall" no "$o"
db=$($Q -b cn=config "(olcSuffix=$B)" dn | sed -n 's/^dn: //p'); a=$($Q -b "$db" -s base olcLastBind olcLastBindPrecision)
echo "$a" | grep -qx 'olcLastBind: TRUE' && echo "$a" | grep -qx 'olcLastBindPrecision: 3600' && echo "$o" | grep -q 'last-bind tracking: on' && t "last-bind tracking on the directory's database ($db), hourly" ok || t "lastbind" no "$a"

# review: flags
o=$(/usr/local/sbin/ltb-svcaccount-review 2>&1); r=$?
echo "$o" | grep -E '^  svcpcinoown ' | grep -q 'NO-OWNER NO-PURPOSE NO-PASSWORD' && echo "$o" | grep -E '^  svcpcigone ' | grep -q 'OWNER-GONE' && echo "$o" | grep -E '^  svcpcitest ' | grep -q 'owner alice' && [ $r = 1 ] && echo "$o" | grep -q "^== $SB" && t "review: the service branch from toolbox.conf, owner/purpose/password flags, exit 1" ok || t "review" no "$r $o"

# svcpasswd: set, sign in with it, logged without the value -- never printed here
/usr/local/sbin/ltb-svcpasswd svcpcitest > $W/out 2>&1; r=$?
sed -n 's/^    //p' $W/out | tail -1 | tr -d '\n' > $W/pw
[ $r = 0 ] && grep -q "Password set for $T1" $W/out && [ "$(wc -c < $W/pw)" = 32 ] && t "ltb-svcpasswd sets a 32-character password (shown once, captured unseen)" ok || t "svcpasswd" no "rc=$r"
ldapwhoami -x -H ldap://127.0.0.1 -D "$T1" -y $W/pw >/dev/null 2>&1 && t "the service account signs in with it" ok || t "bind" no
sleep 1; ! journalctl -t ltb-svcpasswd --since "-10min" --no-pager 2>/dev/null | grep -qF -f $W/pw && journalctl -t ltb-svcpasswd --since "-10min" --no-pager | grep -q "password set for $T1" && t "logged without the value" ok || t "log" no
$Q -b "$T1" -s base pwdLastSuccess | grep -q '^pwdLastSuccess: ' && t "last use recorded (pwdLastSuccess)" ok || t "pwdLastSuccess" no
o=$(/usr/local/sbin/ltb-svcaccount-review 2>&1); echo "$o" | grep -E '^  svcpcitest ' | grep -vq 'NO-PASSWORD' && echo "$o" | grep -E '^  svcpcitest ' | grep -Eq 'last used [0-9]{4}-' && t "review: password set, last use shown" ok || t "review after" no "$(echo "$o" | grep svcpcitest)"
/usr/local/sbin/ltb-svcpasswd svcpcinothere >/dev/null 2>&1; [ $? = 1 ] && t "an unknown name is refused" ok || t "unknown" no

# snapshot: commit, log, diff without hashes; the repository is kept
first0=$(git -C $R rev-list --max-parents=0 HEAD 2>/dev/null)
/usr/local/sbin/ltb-ldap-snapshot "pci test 1" >/dev/null
printf 'dn: %s\nchangetype: modify\nreplace: description\ndescription: changed by the snapshot test\n' "$T1" | $M >/dev/null
o=$(/usr/local/sbin/ltb-ldap-snapshot "pci test 2"); [[ "$o" == snapshot* ]] && t "snapshot committed ($o)" ok || t "snapshot" no "$o"
/usr/local/sbin/ltb-ldap-snapshot log 1 | grep -q 'pci test 2 (by [a-z]' && t "log shows it, with who took it" ok || t "log" no
d=$(/usr/local/sbin/ltb-ldap-snapshot diff HEAD~1 HEAD); echo "$d" | grep -q '^+description: changed by the snapshot test' && ! echo "$d" | grep -qE '^(\+|-)userPassword' && t "diff shows the change, no password hashes" ok || t "diff" no
o=$(/usr/local/sbin/ltb-ldap-snapshot "pci test 3"); [[ "$o" == "no change since"* ]] && t "nothing committed when nothing changed" ok || t "no change" no "$o"
[ "$(stat -c %a $R)" = 700 ] && { [ -z "$first0" ] || [ "$(git -C $R rev-list --max-parents=0 HEAD)" = "$first0" ]; } && bash $PI 2>&1 | grep -q 'snapshot repository /root/backups/ldap-git kept' && t "repository root only and kept (same first commit, install keeps it)" ok || t "repo kept" no
grep -q "^dn: $T1$" <(git -C $R show HEAD:data.ldif) && ! git -C $R show HEAD:data.ldif | grep -q '^dn: cn=config' && t "data snapshot is the directory named by BASE" ok || t "data base" no
echo "RESULT: $pass passed, $fail failed"
