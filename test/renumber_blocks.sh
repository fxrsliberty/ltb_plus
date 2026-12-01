#!/bin/bash
# the test machine: move people to 1000000+ and groups to 2000000+ (same order), primary groups follow.
# Only for a directory whose numbers own no files yet.
set -u; B=dc=example,dc=com; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
bk=/root/backups/ldap; install -d -m 700 $bk; f=$bk/before-number-blocks-$(date +%Y%m%d%H%M%S).ldif; slapcat -n1 -o ldif-wrap=no > $f && echo "backup $f"
python3 - "$B" <<'PY' | $M >/dev/null && echo "renumbered"
import subprocess, sys
B = sys.argv[1]
def search(flt, attrs):
    out = subprocess.run(["ldapsearch","-Q","-LLL","-o","ldif-wrap=no","-Y","EXTERNAL","-H","ldapi:///","-b",B,flt]+attrs, capture_output=True, text=True).stdout
    res = []
    for b in out.strip().split("\n\n"):
        if not b.startswith("dn: "): continue
        d = {"dn": b.split("\n")[0][4:]}
        for l in b.split("\n")[1:]:
            if ": " in l: k, v = l.split(": ", 1); d[k.lower()] = v
        res.append(d)
    return res
groups = sorted(search("(objectClass=posixGroup)", ["gidNumber"]), key=lambda d: int(d["gidnumber"]))
people = sorted(search("(objectClass=posixAccount)", ["uidNumber", "gidNumber"]), key=lambda d: int(d["uidnumber"]))
gmap = {g["gidnumber"]: str(2000000 + i) for i, g in enumerate(groups)}
out = []
for g in groups:
    out.append("dn: %s\nchangetype: modify\nreplace: gidNumber\ngidNumber: %s\n" % (g["dn"], gmap[g["gidnumber"]]))
for i, p in enumerate(people):
    out.append("dn: %s\nchangetype: modify\nreplace: uidNumber\nuidNumber: %d\n-\nreplace: gidNumber\ngidNumber: %s\n" % (p["dn"], 1000000 + i, gmap.get(p["gidnumber"], p["gidnumber"])))
sys.stderr.write("groups %s\n" % ", ".join("%s %s->%s" % (g["dn"].split(",")[0][3:], g["gidnumber"], gmap[g["gidnumber"]]) for g in groups))
sys.stderr.write("people %d -> 1000000..%d\n" % (len(people), 1000000 + len(people) - 1))
print("\n".join(out))
PY
