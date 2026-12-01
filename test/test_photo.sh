#!/bin/bash
# Photo on account creation (Service Desk fork) and in White Pages, as alice. Run as root.
set -u
H=$(hostname -f); B=dc=example,dc=com; R="--resolve $H:443:127.0.0.1"; F=/var/lib/service-desk/settings.json
pass=0; fail=0; t(){ if [ "$2" = ok ]; then pass=$((pass+1)); echo "  PASS $1"; else fail=$((fail+1)); echo "  FAIL $1 ${3:-}"; fi; }
M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"; Q="ldapsearch -Q -LLL -Y EXTERNAL -H ldapi:///"; P="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
W=$(mktemp -d); C=$W/c; O=$W/o
printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\nreplace: userPassword\nuserPassword: %s\n' $B "$(slappasswd -s "$P")" | $M >/dev/null
cp -p $F $W/settings.save 2>/dev/null || echo '{}' > $W/settings.save
cleanup(){ trap "/usr/local/sbin/ltb-toolbox-check --repair >/dev/null 2>&1" RETURN; for u in pat.photo pat.fake pat.large; do ldapdelete -Q -Y EXTERNAL -H ldapi:/// "uid=$u,ou=users,$B" 2>/dev/null; done
  printf 'dn: uid=alice,ou=users,%s\nchangetype: modify\ndelete: userPassword\n' $B | $M >/dev/null 2>&1
  cp -p $W/settings.save $F; chown www-data:www-data $F; rm -rf $W; }
trap cleanup EXIT
php -r '$i=imagecreatetruecolor(1200,900); imagefill($i,0,0,imagecolorallocate($i,30,120,200)); imagepng($i,$argv[1]);' $W/big.png
php -r '$i=imagecreatetruecolor(800,800); imagefill($i,0,0,imagecolorallocate($i,220,30,30)); imagejpeg($i,$argv[1]);' $W/red.jpg
echo "not an image" > $W/fake.jpg
printf 'httpd_username=alice&httpd_password=%s' "$(printf %s "$P" | python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()),end="")')" | curl -sk $R -c $C -b $C -o /dev/null --data-binary @- https://$H/sso/dologin
g(){ curl -skL $R -c $C -b $C -o $O "https://$H/servicedesk/index.php?$1"; }
g "page=settings"; TOKEN=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | sed -E 's/.*value="([0-9a-f]+)"/\1/')
ARGS=(--data-urlencode "token=$TOKEN" --data-urlencode "c[create_identifier_format]=")
for k in $(grep -oE 'name="s\[[a-z_]+\]" value="1" checked' $O | sed -E 's/name="s\[([a-z_]+)\].*/\1/'); do ARGS+=(--data-urlencode "s[$k]=1"); done
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=settings" "${ARGS[@]}"
g "page=create"; grep -q 'name="photo"' $O && grep -q 'multipart/form-data' $O && t "create form has a photo field" ok || t "photo field" no
mk(){ curl -sk $R -c $C -b $C -o $O -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=create" -F action=createentry -F "create_branch=ou=users,$B" -F "identifier0=$1" -F firstname0=Pat -F "lastname0=$2" -F "mail0=$1@example.com" -F "photo=@$3"; }
mk pat.photo Photo $W/big.png >/dev/null
$Q -b "uid=pat.photo,ou=users,$B" -s base jpegPhoto > $W/ph.ldif 2>/dev/null
python3 - $W/ph.ldif <<'PY' && t "stored as JPEG, at most 480 px" ok || t "stored photo" no
import base64,sys,struct
d=open(sys.argv[1]).read().split("jpegPhoto::",1)[1]; b=base64.b64decode("".join(l.strip() for l in d.splitlines()))
assert b[:2]==b"\xff\xd8", "not jpeg"
i=2
while i<len(b):
    m=b[i+1]; L=struct.unpack(">H",b[i+2:i+4])[0]
    if m in (0xC0,0xC2): h,w=struct.unpack(">HH",b[i+5:i+9]); assert max(w,h)<=480 and w==480, (w,h); break
    i+=2+L
PY
DN=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "uid=pat.photo,ou=users,$B")
r=$(curl -sk $R -c $C -b $C -o $W/sd.jpg -w '%{http_code} %{content_type}' "https://$H/servicedesk/index.php?page=photo&dn=$DN"); echo "$r" | grep -q "^200 image/jpeg" && cmp -s <(head -c 2 $W/sd.jpg) <(printf '\xff\xd8') && t "Service Desk account page photo" ok || t "SD photo" no "$r"
r=$(curl -sk $R -c $C -b $C -o $W/wp.img -w '%{http_code} %{content_type}' "https://$H/directory/photo.php?dn=$DN"); s=$(stat -c %s $W/wp.img)
php -r '$i=@imagecreatefromstring(file_get_contents($argv[1])); $c=$i?imagecolorat($i,10,10):0; exit(($i && (($c>>16)&255)<60 && ($c&255)>150) ? 0 : 1);' $W/wp.img && t "White Pages shows the same photo ($r, $s bytes)" ok || t "WP photo" no "$r $s"
# change and remove on the account page
red(){ php -r '$i=@imagecreatefromstring(file_get_contents($argv[1])); $c=$i?imagecolorat($i,10,10):0; exit(($i && (($c>>16)&255)>180 && ($c&255)<80) ? 0 : 1);' "$1"; }
g "page=display&dn=$DN"; grep -q 'action="index.php?page=updatephoto"' $O && t "account page offers change/remove" ok || t "change form" no
FT=$(grep -oE 'name="token" value="[0-9a-f]+"' $O | head -1 | sed -E 's/.*value="([0-9a-f]+)"/\1/')
curl -sk $R -c $C -b $C -o /dev/null "https://$H/servicedesk/index.php?page=updatephoto" -F "dn=uid=pat.photo,ou=users,$B" -F token=forged -F "photo=@$W/red.jpg"
curl -sk $R -c $C -b $C -o $W/x.jpg "https://$H/servicedesk/index.php?page=photo&dn=$DN"; red $W/x.jpg && t "forged token refused" no || t "forged token refused (photo unchanged)" ok
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=updatephoto" -F "dn=uid=pat.photo,ou=users,$B" -F "token=$FT" -F "photo=@$W/red.jpg")
curl -sk $R -c $C -b $C -o $W/wp2.img "https://$H/directory/photo.php?dn=$DN"
echo "$r" | grep -q photosaved && red $W/wp2.img && t "photo changed (White Pages shows the new one)" ok || t "change" no "$r"
r=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{redirect_url}' "https://$H/servicedesk/index.php?page=updatephoto" -F "dn=uid=pat.photo,ou=users,$B" -F "token=$FT" -F action=remove)
code=$(curl -sk $R -c $C -b $C -o /dev/null -w '%{http_code}' "https://$H/servicedesk/index.php?page=photo&dn=$DN")
echo "$r" | grep -q photoremoved && [ "$code" = 404 ] && ! $Q -b "uid=pat.photo,ou=users,$B" -s base jpegPhoto | grep -q jpegPhoto && t "photo removed" ok || t "remove" no "$r $code"
tail -n 6 /var/log/service-desk/audit.log | grep -q '"updatephoto","result":"photosaved"' && tail -n 6 /var/log/service-desk/audit.log | grep -q '"removephoto","result":"photoremoved"' && t "audit lines for change and remove" ok || t "audit" no
mk pat.fake Fake $W/fake.jpg >/dev/null
$Q -b ou=users,$B "(uid=pat.fake)" dn | grep -q ^dn: && t "fake image refused" no || { grep -q "JPEG, PNG or WebP" $O && t "fake image refused, nothing created" ok || t "fake image message" no; }
# a phone-sized picture (several MB) is accepted and scaled down
php -r '$i=imagecreatetruecolor(2000,1500); for($y=0;$y<1500;$y++) for($x=0;$x<2000;$x++) imagesetpixel($i,$x,$y,mt_rand(0,0xffffff)); imagepng($i,$argv[1]);' $W/large.png
sz=$(stat -c %s $W/large.png)
mk pat.large Large $W/large.png >/dev/null
[ "$sz" -gt 3000000 ] && $Q -b "uid=pat.large,ou=users,$B" -s base jpegPhoto | grep -q jpegPhoto && t "a $((sz/1000000)) MB picture is accepted and stored" ok || t "large picture" no "size $sz"
# the account page: choosing a file uploads it; Change photo without a file opens the chooser
g "page=display&dn=uid%3Dalice%2Cou%3Dusers%2Cdc%3Dexample%2Cdc%3Dcom"
grep -q 'name="photo"[^>]*onchange="if (this.files.length) { this.form.submit(); }"' $O && grep -q 'if (!f.files.length) { f.click(); return false; }' $O && t "account page: choosing a file uploads it" ok || t "photo form js" no
echo "RESULT: $pass passed, $fail failed"
