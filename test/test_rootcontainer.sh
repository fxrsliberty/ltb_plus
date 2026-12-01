#!/bin/bash
# Create entry > Container at the top of the directory, marked for people or groups, offered at once. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o
cleanup(){ for d in ou=inner,ou=zzrootp,$B ou=zzrootp,$B ou=zzrootg,$B; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$d" >/dev/null 2>&1; done
  printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
g "page=createcontext"
grep -q "<option value=\"$B\">Top of the directory" $O && t "Inside offers the top of the directory" ok || t "root option" no
grep -q 'id="create_holds"' $O && grep -q '<option value="people"' $O && t "Will hold: People / Groups" ok || t "holds choice" no
mk(){ curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=createcontext" --data-urlencode action=createcontext --data-urlencode "parent=$1" --data-urlencode "name=$2" --data-urlencode "holds=$3"; }
u=$(mk "$B" zzrootp people); [[ "$u" == *contextcreateok* ]] && $Q -b "ou=zzrootp,$B" -s base businessCategory | grep -q "businessCategory: people" && t "main branch for people created (businessCategory people)" ok || t "create people branch" no "$u"
u=$(mk "$B" zzrootg groups); [[ "$u" == *contextcreateok* ]] && $Q -b "ou=zzrootg,$B" -s base businessCategory | grep -q "businessCategory: groups" && t "main branch for groups created" ok || t "create groups branch" no "$u"
g "page=create"; grep -q "value=\"ou=zzrootp,$B\"" $O && ! grep -q "value=\"ou=zzrootg,$B\"" $O && t "person form offers the people branch only" ok || t "person branches" no
g "page=creategroup"; grep -q "ou=zzrootg,$B" $O && ! grep -q "ou=zzrootp,$B" $O && t "group form offers the groups branch only" ok || t "group branches" no
u=$(mk "ou=zzrootp,$B" inner people); [[ "$u" == *contextcreateok* ]] && ! $Q -b "ou=inner,ou=zzrootp,$B" -s base businessCategory | grep -q businessCategory && t "a container inside it: no mark needed (inherits)" ok || t "inner" no "$u"
g "page=create"; grep -q "value=\"ou=inner,ou=zzrootp,$B\"" $O && t "the inner container is offered for people" ok || t "inner offered" no
g "page=createcontext"; grep -q "ou=zzrootp,$B\">zzrootp (Person)" $O && t "the new branch is a parent choice for people" ok || t "parent choice" no "$(grep -o "ou=zzrootp,$B\">[^<]*" $O | head -1)"
echo "RESULT: $pass passed, $fail failed"
