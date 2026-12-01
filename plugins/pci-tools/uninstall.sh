#!/bin/bash
# pci-tools plugin: removed by ltb-toolbox-install.sh when a later kit no longer has it. Takes the three tools
# away; the snapshot repository (/root/backups/ldap-git) and last-bind tracking are left as they are.
rm -f /usr/local/sbin/ltb-svcaccount-review /usr/local/sbin/ltb-svcpasswd /usr/local/sbin/ltb-ldap-snapshot
echo "pci-tools tools removed; /root/backups/ldap-git and last-bind tracking kept"
