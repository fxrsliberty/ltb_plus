#!/bin/bash
# Directory Tree (browse), as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
W=$(mktemp -d); C=$W/c; O=$W/o; trap 'printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=directory_tree "$@"; }
code=$(curl -sk $R -o /dev/null -w '%{http_code}' "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=directory_tree --data-urlencode op=children)
[ "$code" = 302 -o "$code" = 401 ] && t "signed out: tree data refused ($code)" ok || t "signed out" no "$code"
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=welcome"
grep -q 'page=directorytree' $O && t "Directory Tree in the Dashboards menu" ok || t "menu" no
grep -q 'id="welcome-tree"' $O && t "Directory Tree button on the welcome page" ok || t "welcome button" no
python3 - $O <<'PY2' && t "Dashboards menu: Directory Tree right under List of all groups, above the divider" ok || t "menu order" no
import re,sys
p=open(sys.argv[1]).read(); m=re.search(r'dropdown-menu">(.*?)</ul>', p, re.S).group(1)
i_groups, i_tree, i_div = m.find("page=searchallgroups"), m.find("page=directorytree"), m.find("dropdown-divider")
assert 0 <= i_groups < i_tree < (i_div if i_div >= 0 else 10**9), (i_groups, i_tree, i_div)
PY2
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=directorytree"; grep -q 'id="directory-tree-page"' $O && grep -q 'js/directory_tree.js' $O && t "tree page loads" ok || t "tree page" no
api --data-urlencode op=children --data-urlencode "dn=$B" > $O
python3 - $O <<'PY' && t "top level: containers first, with expanders" ok || t "children" no "$(head -c 300 $O)"
import json,sys
d=json.load(open(sys.argv[1]))['entries']; labels=[e['label'] for e in d]
assert 'ou=users' in labels and 'ou=groups' in labels, labels
assert all(e['kind']=='container' for e in d if e['label'].startswith('ou=')), d
assert [e for e in d if e['label']=='ou=users'][0]['children'] is True
PY
api --data-urlencode op=entry --data-urlencode "dn=uid=alice,ou=users,$B" > $O
python3 - $O <<'PY' && t "alice: password hidden, binary values by size, link to her page" ok || t "entry" no "$(head -c 300 $O)"
import json,sys
d=json.load(open(sys.argv[1])); a={x['name'].lower():x for x in d['attributes']}
assert a['userpassword']['note']=='set' and a['userpassword']['values']==[], a['userpassword']
assert 'jpegphoto' not in a or a['jpegphoto']['note'].startswith('binary:'), a.get('jpegphoto')
assert 'page=display' in d['link'] and d['kind']=='person'
PY
api --data-urlencode op=entry --data-urlencode "dn=uid=alice,ou=users,$B" | python3 -c "import json,sys;a={x['name'].lower():x for x in json.load(sys.stdin)['attributes']};assert any('cn=admins' in v for v in a['memberof']['values'])" && t "entry shows memberOf (alice in admins)" ok || t "memberOf shown" no
api --data-urlencode op=entry --data-urlencode "dn=cn=config" | grep -q noentriesfound && t "outside the directory base refused" ok || t "outside base" no
api --data-urlencode op=children --data-urlencode "dn=$B" | python3 -c "import json,sys;assert 'cn=numbering' not in [e['label'] for e in json.load(sys.stdin)['entries']]" && t "numbering counters not listed" ok || t "numbering hidden from the list" no
api --data-urlencode op=entry --data-urlencode "dn=cn=users,cn=numbering,$B" | grep -q noentriesfound && t "numbering counters cannot be opened" ok || t "numbering entry refused" no
api --data-urlencode op=children --data-urlencode "dn=cn=numbering,$B" | grep -q noentriesfound && t "numbering container cannot be expanded" ok || t "numbering children refused" no
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
ldapsearch -x -LLL -H ldap://127.0.0.1 -D "uid=alice,ou=users,$B" -w "$P" -b "cn=numbering,$B" dn 2>/dev/null | grep -q "^dn:" && t "a signed-in person cannot read the counters in the directory" no || t "a signed-in person cannot read the counters in the directory" ok
printf 'dn: cn=users,cn=numbering,%s\nchangetype: modify\nreplace: uidNumber\nuidNumber: 1\n' $B | ldapmodify -x -H ldap://127.0.0.1 -D "uid=alice,ou=users,$B" -w "$P" >/dev/null 2>&1 && t "a person cannot change a counter" no || t "a person cannot change a counter" ok
echo "RESULT: $pass passed, $fail failed"
