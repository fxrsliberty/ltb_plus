#!/bin/bash
# Top search: people, groups and containers. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o; trap 'printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
s(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=search" --data-urlencode "search=$1"; }
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=welcome"; grep -q 'placeholder="Search people, groups and containers"' $O && t "search box says what it searches" ok || t "placeholder" no
s adm; grep -q 'id="search-groups"' $O && python3 -c "import re,sys;p=open('$O').read();g=re.search(r'id=\"search-groups\".*?</ul>',p,re.S).group(0);assert 'admins' in g" && t "groups found by part of the name (adm -> admins)" ok || t "groups" no
s user; python3 -c "import re,sys;p=open('$O').read();c=re.search(r'id=\"search-containers\".*?</ul>',p,re.S).group(0);assert '>users<' in c and 'page=directorytree' in c" && t "containers found (user -> users) with Show in Directory Tree" ok || t "containers" no
s zzznothing; grep -q 'None found' $O && t "nothing found is said plainly" ok || t "none" no
r=$(curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=search-api --data-urlencode search_query=ali --data-urlencode action=search 2>/dev/null)
echo "$r" | python3 -c 'import json,sys;assert json.load(sys.stdin)["recordsTotal"]>=1' && t "people still found by part of the name (ali -> alice)" ok || t "people" no "$(echo "$r" | head -c 200)"
s numbering; ! grep -q 'cn=numbering' $O && t "the numbering counters never show" ok || t "hidden" no
u=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=search" --data-urlencode "search="); [[ "$u" == *page=searchall* ]] && t "an empty search shows the full account list" ok || t "empty search" no "$u"
r=$(curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=search-api --data-urlencode action=searchall --data-urlencode "search[value]=a(*" --data-urlencode draw=1 --data-urlencode start=0 --data-urlencode length=10)
echo "$r" | python3 -c 'import json,sys;d=json.load(sys.stdin);assert d["recordsTotal"]==0 and not d.get("error")' && t "filter text with ( * is taken literally (no error, no match)" ok || t "filter escaping" no "$(echo "$r" | head -c 200)"
# groups match, people do not: the people part says "No people found" (the table's count line, drawn in the browser)
s printers; python3 - $O <<'PY' && t "search page carries 'No people found' for its people part" ok || t "nopeoplefound message" no
import re,sys,json,base64
p=open(sys.argv[1]).read(); c=json.loads(base64.b64decode(re.search(r'atob\("([^"]+)"\)',p).group(1)))
assert c["messages"]["nopeoplefound"]=="No people found" and c["messages"]["noentriesfound"]=="No entries found"
PY
curl -skL $R -c $C -b $C -o $W/v.js "https://$H/servicedesk/js/value-renderer.js"
if command -v node >/dev/null; then
  r=$(node -e '
    const fs=require("fs"); let html=""; global.$=()=>({html:(m)=>{html=m;}}); global.DataTable=function(){return {page:{info:()=>({recordsTotal:0})}}};
    eval(fs.readFileSync(process.argv[1],"utf8")+";global.u=updateEntriesCount;");
    const m={title_search:"Search results:",noentriesfound:"No entries found",nopeoplefound:"No people found",title_searchall:"All accounts:"};
    u(null,{messages:m},"search"); const a=html; u(null,{messages:m},"searchall"); console.log(a+"|"+html);' $W/v.js 2>&1)
  [ "$r" = "Search results: No people found|All accounts: No entries found" ] && t "top search: 'No people found'; other lists keep 'No entries found'" ok || t "count line" no "$r"
else
  grep -q 'searchaction == "search" && messages\["nopeoplefound"\]' $W/v.js && t "top search uses 'No people found' (script check, no node here)" ok || t "count line script" no
fi
echo "RESULT: $pass passed, $fail failed"
