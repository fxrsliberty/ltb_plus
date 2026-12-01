# pci-tools plugin: what the tools read from the LDAP ToolBox installation (shared by the Python tools).
#   /etc/ltb-toolbox/toolbox.conf   BASE, BIND_DN, DISABLED_GROUP (written by ltb-toolbox-install.sh)
#   /etc/ltb-toolbox/pci-tools.conf  optional: SERVICE_BASES='dn;dn' -- the branches holding service
#                                   accounts (default: the branch of BIND_DN, Service Desk's own account)
import re

ENV = {"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C"}


def read_conf(path):
    out = {}
    try:
        for line in open(path):
            m = re.match(r"^([A-Z_]+)='?(.*?)'?\s*$", line)
            if m: out[m.group(1)] = m.group(2)
    except OSError:
        pass
    return out


def settings():
    c = read_conf("/etc/ltb-toolbox/toolbox.conf")
    c.update(read_conf("/etc/ltb-toolbox/pci-tools.conf"))
    if not c.get("BASE"):
        raise SystemExit("no BASE in /etc/ltb-toolbox/toolbox.conf: install the LDAP ToolBox first")
    bases = [b.strip() for b in c.get("SERVICE_BASES", "").split(";") if b.strip()]
    if not bases and c.get("BIND_DN") and "," in c["BIND_DN"]:
        bases = [c["BIND_DN"].split(",", 1)[1]]
    c["service_bases"] = bases
    return c
