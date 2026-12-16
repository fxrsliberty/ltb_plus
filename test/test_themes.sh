#!/bin/bash
# Color themes: every kit theme installed, /theme/theme.css follows the Settings page choice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"; SF=/var/lib/service-desk/settings.json
cp -p $SF /root/tmp/settings.json.themes 2>/dev/null
W=$(mktemp -d); C=$W/c; O=$W/o
trap 'cp -p /root/tmp/settings.json.themes '$SF' 2>/dev/null; printf "dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n" '$B' | '"$M"' >/dev/null 2>&1; rm -rf $W' EXIT
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
for th in green blue red grey orange; do [ -r /var/www/ltb-toolbox/themes/$th/theme.css ] || { miss=1; }; done; [ -z "${miss:-}" ] && t "kit themes green blue red grey orange installed" ok || t "themes installed" no
css(){ curl -sk $R "https://$H/theme/theme.css"; }
curl -sk $R -o /dev/null -w '%{content_type}' "https://$H/theme/theme.css" | grep -q "text/css" && t "/theme/theme.css is CSS" ok || t "content type" no
for f in / /sso/login.html; do curl -sk $R "https://$H$f" | grep -q 'href="/theme/theme.css"' && t "$f links the theme" ok || t "$f link" no; done
head -1 /var/www/ltb-toolbox/ltb-toolbox.css | grep -q '@import url("/theme/theme.css")' && t "White Pages / Self Service Password stylesheet imports the theme" ok || t "import" no
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?page=settings"
grep -q 'name="c\[theme\]"' $O && grep -q '>Green<' $O && grep -q '>Blue<' $O && ! grep -q '&amp;#039;' $O && t "Settings: theme picker with Green and Blue" ok || t "picker" no
grep -q 'href="/theme/theme.css"' $O && t "Service Desk loads the theme" ok || t "sd custom css" no
tok=$(sed -n 's/.*name="token" value="\([^"]*\)".*/\1/p' $O | head -1)
# keep every switch and role as shown; change only the theme
form(){ python3 - "$O" "$1" "$tok" <<'PY'
import sys,re,html
p=open(sys.argv[1]).read(); out=["token="+sys.argv[3], "c[theme]="+sys.argv[2]]
for m in re.finditer(r'<input class="form-check-input" type="checkbox"[^>]*name="(s\[[^"]+\])"[^>]*?( checked)?>', p):
    if m.group(2): out.append(m.group(1)+"=1")
for m in re.finditer(r'<select[^>]*name="((?:r|c)\[[^"]+\])"[^>]*>(.*?)</select>', p, re.S):
    if m.group(1)=="c[theme]": continue
    sel=re.search(r'<option value="([^"]*)"[^>]*selected', m.group(2)); out.append(m.group(1)+"="+(sel.group(1) if sel else ""))
print("&".join(x.replace("[","%5B").replace("]","%5D") for x in out))
PY
}
def=$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $theme;' 2>/dev/null)
other=$([ "$def" = blue ] && echo green || echo blue)
curl -sk $R -c $C -b $C -o /dev/null --data "$(form $other)" "https://$H/servicedesk/index.php?page=settings"
grep -q "\"theme\": \"$other\"" $SF && t "picking $other is saved" ok || t "save" no "$(cat $SF | tr -d '\n' | head -c 200)"
css | head -1 | grep -qi "$other" && t "/theme/theme.css now serves $other" ok || t "serve picked" no "$(css | head -1)"
python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));d["theme"]="../../etc";json.dump(d,open(sys.argv[1],"w"))' $SF
css | head -1 | grep -qi "$(php -r 'include "/opt/ltb-toolbox/service-desk/conf/config.inc.php"; echo $theme;')" && t "a bad stored name falls back to the installed theme" ok || t "fallback" no
echo "RESULT: $pass passed, $fail failed"
