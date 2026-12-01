#!/bin/bash
# Add the password policy (module, overlay, default policy) to the EXISTING test directory, keeping its data.
set -u; B=dc=example,dc=com; M="ldapmodify -Q -Y EXTERNAL -H ldapi:///"
Q="ldapsearch -Q -LLL -o ldif-wrap=no -Y EXTERNAL -H ldapi:///"
$Q -b cn=config "(olcModuleLoad=ppolicy)" dn | grep -q ^dn: || printf 'dn: cn=module{0},cn=config\nchangetype: modify\nadd: olcModuleLoad\nolcModuleLoad: ppolicy\n' | $M >/dev/null && echo "module loaded"
$Q -b "ou=policies,$B" -s base dn 2>/dev/null | grep -q ^dn: || $M >/dev/null <<L && echo "default policy added"
dn: ou=policies,$B
changetype: add
objectClass: organizationalUnit
ou: policies

dn: cn=default,ou=policies,$B
changetype: add
objectClass: pwdPolicy
objectClass: device
cn: default
pwdAttribute: userPassword
pwdLockout: TRUE
pwdMaxFailure: 5
pwdLockoutDuration: 900
pwdFailureCountInterval: 900
pwdMaxAge: 0
pwdInHistory: 5
pwdCheckQuality: 1
pwdMinLength: 12
L
$Q -b "olcDatabase={1}mdb,cn=config" "(olcOverlay=ppolicy)" dn | grep -q ^dn: || $M >/dev/null <<L && echo "overlay added"
dn: olcOverlay=ppolicy,olcDatabase={1}mdb,cn=config
changetype: add
objectClass: olcOverlayConfig
objectClass: olcPPolicyConfig
olcOverlay: ppolicy
olcPPolicyDefault: cn=default,ou=policies,$B
olcPPolicyHashCleartext: TRUE
olcPPolicyUseLockout: TRUE
L
echo "attributes: $($Q -b cn=Subschema -s base attributeTypes | grep -oE "NAME '(pwdAccountLockedTime|pwdAccountDisabled)'" | tr '\n' ' ')"
echo "people: $($Q -b ou=users,$B uid | grep -c '^uid:'), alice photo: $($Q -b uid=alice,ou=users,$B -s base jpegPhoto | grep -c jpegPhoto)"
