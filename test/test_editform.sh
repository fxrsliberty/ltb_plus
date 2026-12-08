#!/bin/bash
# One form for creating and editing (Service Desk fork): person, group and container edit pages share the
# Create entry layout; identifier, location and Linux numbers read-only; photo in the form; tree Edit
# buttons. As alice (admin). Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o; D="uid=carol,ou=users,$B"; G="cn=printers,ou=groups,$B"; U="ou=departments,ou=groups,$B"
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
$Q -b "$D" -s base title > $W/carol.title; $Q -b "$G" -s base description > $W/g.desc; $Q -b "$U" -s base description > $W/u.desc
restore(){ local dn=$1 attr=$2 f=$3; v=$(sed -n "s/^$attr: //p" $f | head -1)
  if [ -n "$v" ]; then printf 'dn: %s\nchangetype: modify\nreplace: %s\n%s: %s\n' "$dn" $attr $attr "$v"; else printf 'dn: %s\nchangetype: modify\nreplace: %s\n' "$dn" $attr; fi | $M >/dev/null 2>&1; }
cleanup(){ restore "$D" title $W/carol.title; restore "$G" description $W/g.desc; restore "$U" description $W/u.desc
  printf 'dn: %s\nchangetype: modify\nreplace: jpegPhoto\n' "$D" | $M >/dev/null 2>&1
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1; rm -rf $W; }
trap cleanup EXIT
php -r '$i=imagecreatetruecolor(600,400); imagefill($i,0,0,imagecolorallocate($i,30,160,90)); imagepng($i,$argv[1]);' $W/p.png
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
# the form's fields as curl -F arguments (python reads the edit form), with overrides name=value
formargs(){ python3 - $O "$@" <<'PY'
import sys, html.parser
page, over = sys.argv[1], dict(a.split("=", 1) for a in sys.argv[2:])
class F(html.parser.HTMLParser):
    def __init__(s): super().__init__(); s.f = {}; s.inform = False
    def handle_starttag(s, tag, a):
        a = dict(a)
        if tag == "form" and "multipart" in (a.get("enctype") or ""): s.inform = True
        if s.inform and tag == "input" and a.get("name") and a.get("type") not in ("file", "checkbox") and a.get("readonly") is None:
            s.f[a["name"]] = a.get("value") or ""
    def handle_endtag(s, tag):
        if tag == "form": s.inform = False
p = F(); p.feed(open(page).read()); p.f.update(over)
for k, v in p.f.items(): print("%s=%s" % (k, v))
PY
}

g "page=create"
n=$(grep -oE 'id="create_(identifier|firstname|lastname|mail|title|phone|mobile|organizationalunit|manager)"' $O | sort -u | wc -l)
[ "$n" = 9 ] && t "Create entry shows the 9 fields of the one field list" ok || t "create fields" no "$n"
g "page=update&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$D")"
grep -q 'id="create_type"' $O && t "edit has no type choice" no || t "edit page: no type choice" ok
n=$(grep -oE 'id="create_(firstname|lastname|mail|title|phone|mobile|organizationalunit|manager)"' $O | sort -u | wc -l)
[ "$n" = 8 ] && t "edit page shows the same fields as Create entry" ok || t "edit fields" no "$n"
python3 - $O <<'PY' && t "identifier and location shown read-only" ok || t "read-only identifier/location" no
import re,sys
p=open(sys.argv[1]).read()
assert re.search(r'id="create_identifier".*?value="carol" readonly', p, re.S)
assert re.search(r'id="create_branch".*?value="users" readonly', p, re.S)
assert 'name="identifier0"' not in p
PY
grep -q 'id="edit_posix"' $O && grep -qE 'value="1000002" readonly' $O && grep -q '(staff)' $O && t "Linux login shown read-only (uid 1000002, group staff)" ok || t "posix read-only" no
grep -q 'name="photo"' $O && grep -q 'name="token"' $O && ! grep -qi 'type="password"' $O && t "photo field and form token, no password field" ok || t "photo/token/password" no
# save a title through the edit form
ARGS=(); while IFS= read -r l; do ARGS+=(-F "$l"); done < <(formargs title0="Lead engineer")
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=update" "${ARGS[@]}"
$Q -b "$D" -s base title | grep -qx "title: Lead engineer" && t "edit saves a field (title)" ok || t "save title" no "$($Q -b "$D" -s base title)"
grep "uid=carol" /var/log/service-desk/audit.log | grep -q updateentry && t "audit log records the edit" ok || t "audit" no
# photo through the same form, then removed with the check box
g "page=update&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$D")"
ARGS=(); while IFS= read -r l; do ARGS+=(-F "$l"); done < <(formargs)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=update" "${ARGS[@]}" -F "photo=@$W/p.png"
$Q -b "$D" -s base jpegPhoto | grep -q "^jpegPhoto::" && t "photo added through the edit form" ok || t "photo via edit" no
g "page=update&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$D")"
grep -q 'id="photo-remove"' $O && t "edit form offers to remove the photo" ok || t "remove offered" no
ARGS=(); while IFS= read -r l; do ARGS+=(-F "$l"); done < <(formargs)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=update" "${ARGS[@]}" -F photo_remove=1
$Q -b "$D" -s base jpegPhoto | grep -q "^jpegPhoto::" && t "photo removed" no || t "photo removed with the check box" ok
# a wrong form token changes nothing
ARGS=(); while IFS= read -r l; do ARGS+=(-F "$l"); done < <(formargs title0="Should not save" token=wrong)
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=update" "${ARGS[@]}"
$Q -b "$D" -s base title | grep -q "Should not save" && t "wrong token refused" no || t "wrong form token: nothing saved" ok
# a person named cn=first.last (like the directory server): the form must not rewrite cn (the naming attribute), the full name goes to displayName
N="cn=dave.test,ou=users,$B"
printf 'dn: %s\nchangetype: add\nobjectClass: inetOrgPerson\ncn: dave.test\nsn: Test\ngivenName: Dave\ndisplayName: Dave Test\n' "$N" | $M >/dev/null 2>&1
g "page=update&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$N")"
ARGS=(); while IFS= read -r l; do ARGS+=(-F "$l"); done < <(formargs title0="Tester" firstname0="David")
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=update" "${ARGS[@]}"
$Q -b "$N" -s base title | grep -qx "title: Tester" && t "edit of a cn=first.last person saves (cn is the naming attribute)" ok || t "save cn=first.last person" no "$($Q -b "$N" -s base title)"
$Q -b "$N" -s base cn displayName | tr '\n' ' ' | grep -q "cn: dave.test" && $Q -b "$N" -s base displayName | grep -qx "displayName: David Test" && t "cn kept, displayName follows the name (David Test)" ok || t "cn/displayName" no "$($Q -b "$N" -s base cn displayName | tr '\n' ' ')"
ldapdelete -Q -Y EXTERNAL -H ldapi:/// "$N" 2>/dev/null
# group
g "page=updategroup&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$G")"
grep -qE 'name="name"[^>]*value="printers"[^>]*readonly|value="printers" readonly' $O && grep -q 'id="edit_posix"' $O && grep -q 'id="edit_members"' $O && ! grep -q 'id="create_type"' $O && t "group edit: same layout, name read-only, group number, members link" ok || t "group edit page" no
TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
curl -sk $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=updategroup" --data-urlencode action=updategroup --data-urlencode "dn=$G" --data-urlencode "token=$TOKEN" --data-urlencode "description=Printer operators (edited)"
$Q -b "$G" -s base description | grep -q "(edited)" && grep -q "Group saved" $O && t "group description saved" ok || t "group save" no
g "page=display&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$G")"; grep -q 'id="group-edit"' $O && t "group page has an Edit button" ok || t "group edit button" no
# container
g "page=updatecontext&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$U")"
grep -qE 'value="departments" readonly' $O && grep -qE 'value="groups" readonly' $O && t "container edit: name and location read-only" ok || t "container edit page" no
TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
curl -sk $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=updatecontext" --data-urlencode action=updatecontext --data-urlencode "dn=$U" --data-urlencode "token=$TOKEN" --data-urlencode "description=Department groups (edited)"
$Q -b "$U" -s base description | grep -q "(edited)" && t "container description saved" ok || t "container save" no
# container Edit = Create/Edit with this container as the location: add inside it, see what it holds
g "page=updatecontext&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$U")"
grep -q 'id="add-group"' $O && grep -q 'id="add-container"' $O && ! grep -q 'id="add-person"' $O && t "group container offers Group and Container inside (no Person)" ok || t "add inside (groups)" no
grep -qE '2 groups' $O && t "container shows what it holds (2 groups)" ok || t "holds" no "$(grep -oE '[0-9]+ (people|groups|containers)' $O | tr '\n' ' ')"
g "page=updatecontext&dn=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "ou=users,$B")"
grep -q 'id="add-person"' $O && t "people container offers Person inside" ok || t "add person inside" no
enc(){ python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))" "$1"; }
g "page=creategroup&branch=$(enc "$U")"; grep -qE "<option value=\"$U\" selected" $O && t "Group inside: Create entry opens with the container chosen" ok || t "group preselect" no
g "page=createcontext&parent=$(enc "$U")"; grep -qE "<option value=\"$U\" selected" $O && t "Container inside: parent chosen" ok || t "container preselect" no
g "page=create&context=$(enc "ou=users,$B")"; grep -qE "<option value=\"ou=users,$B\" selected" $O && t "Person inside: location chosen" ok || t "person preselect" no
# Show in Directory Tree: opens the tree at the entry (person, group, container, and after creating a container)
g "page=display&dn=$(enc "$D")"; grep -q "id=\"show-in-tree\" href=\"index.php?page=directorytree&dn=uid%3Dcarol" $O && t "person page: Show in Directory Tree at the person" ok || t "person tree button" no "$(grep -o 'show-in-tree[^>]*' $O | head -1)"
g "page=display&dn=$(enc "$G")"; grep -q 'id="show-in-tree"' $O && t "group page: Show in Directory Tree" ok || t "group tree button" no
g "page=updatecontext&dn=$(enc "$U")"; grep -q "id=\"show-in-tree\" href=\"index.php?page=directorytree&dn=ou%3Ddepartments" $O && t "container edit: Show in Directory Tree at the container" ok || t "container tree button" no
g "page=directorytree&dn=$(enc "$U")"; grep -q "data-open=\"$U\"" $O && t "tree page takes the entry to open at" ok || t "tree data-open" no
g "page=createcontext&parent=$(enc "$U")"; TOKEN=x
loc=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=createcontext" --data-urlencode action=createcontext --data-urlencode "parent=$U" --data-urlencode name=zztreetest --data-urlencode description=x)
echo "$loc" | grep -q "createddn=ou%3Dzztreetest" && echo "$loc" | grep -q "parent=ou%3Ddepartments" && t "after creating: redirect carries the new entry and keeps the parent" ok || t "create redirect" no "$loc"
curl -skL $R -c $C -b $C -o $O "$loc"; grep -q 'id="show-in-tree"' $O && grep -qE "<option value=\"$U\" selected" $O && t "created message offers Show in Directory Tree; parent still chosen" ok || t "created message" no
ldapdelete -Q -Y EXTERNAL -H ldapi:/// "ou=zztreetest,$U" 2>/dev/null
# tree Edit links
api(){ curl -sk $R -c $C -b $C "https://$H/servicedesk/index.php" --data-urlencode apiendpoint=directory_tree --data-urlencode op=entry --data-urlencode "dn=$1"; }
api "$D" | grep -q 'page=display&dn=' && api "$G" | grep -q 'page=updategroup&dn=' && api "$U" | grep -q 'page=updatecontext&dn=' && t "Directory Tree offers Edit for person, group and container" ok || t "tree edit links" no
api "cn=default,ou=policies,$B" | python3 -c "import json,sys;assert json.load(sys.stdin)['edit']==''" && t "no Edit for other entries (password policy)" ok || t "policy has no edit" no
echo "RESULT: $pass passed, $fail failed"
