#!/bin/bash
# Backup and restore (ltb-toolbox-backup / ltb-toolbox-restore). Run as root on the test machine.
set -u
B=dc=example,dc=com; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:///"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
D=/root/tmp/zz-backups; rm -rf $D
count(){ $Q -b $B dn | grep -c '^dn:'; }
before=$(count)
out=$(/usr/local/sbin/ltb-toolbox-backup --dir $D --keep 14 2>&1); rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "^backup $D/" && t "backup made ($out)" ok || t "backup" no "$out"
BK=$(ls -1d $D/*-* | tail -1)
[ "$(stat -c %a $D) $(stat -c %a $BK)" = "700 700" ] && t "backup folders root only (700)" ok || t "perms" no "$(stat -c %a $D $BK)"
(cd $BK && sha256sum -c --quiet SHA256SUMS) && [ -f $BK/config.ldif.gz ] && [ -f $BK/settings.tar.gz ] && ls $BK/db-*.ldif.gz >/dev/null 2>&1 && t "config, data, settings, checksums present" ok || t "contents" no "$(ls $BK)"
grep -q "^database .*|$B|.*|$before$" $BK/MANIFEST && t "manifest counts $before entries" ok || t "manifest" no "$(cat $BK/MANIFEST)"
zcat $BK/db-*.ldif.gz | grep -q "^pwdChangedTime\|^entryUUID" && t "operational attributes kept (entryUUID ...)" ok || t "operational attrs" no
# change the directory, then restore
printf 'dn: ou=zzrestoretest,%s\nchangetype: add\nobjectClass: organizationalUnit\nou: zzrestoretest\n' $B | $M >/dev/null
[ "$(count)" = $((before + 1)) ] && t "directory changed after the backup (+1 entry)" ok || t "change" no
/usr/local/sbin/ltb-toolbox-restore --list --dir $D | grep -q "$BK" && t "restore --list shows the backup" ok || t "list" no
cp -a $BK $D/zz-damaged; echo x | gzip >> $D/zz-damaged/db-*.ldif.gz 2>/dev/null; zcat -f $D/zz-damaged/config.ldif.gz >/dev/null
printf 'garbage' >> "$(ls $D/zz-damaged/db-*.ldif.gz | head -1)"
/usr/local/sbin/ltb-toolbox-restore $D/zz-damaged --yes 2>&1 | grep -q "damaged" && [ "$(count)" = $((before + 1)) ] && t "a damaged backup is refused, nothing changed" ok || t "damaged" no
rm -rf $D/zz-damaged
out=$(/usr/local/sbin/ltb-toolbox-restore $BK --yes 2>&1); rc=$?
[ $rc = 0 ] && echo "$out" | grep -q "^restored" && t "restore with --yes ($(echo "$out" | tail -1 | cut -c1-70))" ok || t "restore" no "$(echo "$out" | tail -3)"
[ "$(count)" = "$before" ] && ! $Q -b "ou=zzrestoretest,$B" -s base dn >/dev/null 2>&1 && t "the entry added after the backup is gone; $before entries" ok || t "restored content" no "$(count)"
systemctl is-active -q slapd && ldapwhoami -Q -Y EXTERNAL -H ldapi:/// >/dev/null && t "slapd running after the restore" ok || t "slapd" no
ls -d /root/backups/ldap/pre-restore-* >/dev/null 2>&1 && t "previous directory kept in /root/backups/ldap/pre-restore-*" ok || t "pre-restore kept" no
code=$(curl -sk -o /dev/null -w '%{http_code}' --resolve "$(hostname -f):443:127.0.0.1" "https://$(hostname -f)/sso/login.html"); [ "$code" = 200 ] && t "web sign-in page answers after the restore" ok || t "web" no "$code"
systemctl is-enabled ltb-toolbox-backup.timer >/dev/null 2>&1 && t "nightly backup timer enabled" ok || t "timer" no
/usr/local/sbin/ltb-toolbox-check >/dev/null 2>&1 && t "directory in step after the restore (ltb-toolbox-check)" ok || t "check" no "$(/usr/local/sbin/ltb-toolbox-check 2>&1 | head -2)"
rm -rf $D; ls -1dt /root/backups/ldap/pre-restore-* 2>/dev/null | tail -n +3 | xargs -r rm -rf
echo "RESULT: $pass passed, $fail failed"
