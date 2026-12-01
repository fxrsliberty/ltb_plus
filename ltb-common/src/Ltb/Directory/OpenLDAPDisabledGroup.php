<?php

namespace Ltb\Directory;

/**
 * Disable / enable accounts on an OpenLDAP without the pwdAccountDisabled attribute (stock OpenLDAP 2.6).
 *
 * The parent class disables an account by setting pwdAccountDisabled. When a disabled-accounts group is
 * configured, a disabled account here is instead: permanently locked (pwdAccountLockedTime 000001010000Z, which the
 * password policy enforces) AND a member of a "disabled accounts" group. The group tells "disabled" from
 * a manual lock, which uses the same permanent value. Disabled accounts are not reported as locked, and
 * unlockAccount refuses them (enableAccount re-opens them). Without a group, the parent's behaviour is
 * unchanged.
 *
 *   new OpenLDAPDisabledGroup($ldapInstance, "cn=disabled-accounts,ou=groups,dc=example,dc=com", "member")
 */
class OpenLDAPDisabledGroup extends OpenLDAP {

    const FOREVER = "000001010000Z";
    private $ldapInstance; private $group; private $memberAttr;
    private $native = null; private $members = null;

    public function __construct($ldapInstance, $group, $memberAttr) {
        $this->ldapInstance = $ldapInstance; $this->group = $group; $this->memberAttr = strtolower($memberAttr);
    }

    private function conn() { $c = $this->ldapInstance->connect(); return $c[0]; }

    # upstream behaviour (pwdAccountDisabled) only when no disabled-accounts group is configured: a schema may
    # carry an attribute of that name that is not usable on people entries (seen: "Object class violation"),
    # and a configured group is the site's own definition of "disabled"
    private function native() {
        if ($this->native === null) { $this->native = !$this->group; }
        return $this->native;
    }

    # a disabled group that is also a Linux group (rfc2307bis hybrid) keeps memberUid in step with member
    private function syncUid($ldap, $dn, $add) {
        if (!\Ltb\GroupMembers::isPosixWithMembers($ldap, $this->group)) { return; }
        $uid = \Ltb\GroupMembers::memberValue($ldap, "memberUid", $dn, "uid");
        if ($uid === "") { return; }
        if ($add) { @\Ltb\PhpLDAP::ldap_mod_add($ldap, $this->group, array("memberUid" => array($uid))); }
        else { @\Ltb\PhpLDAP::ldap_mod_del($ldap, $this->group, array("memberUid" => array($uid))); }
    }

    private function key($dn) { return strtolower(preg_replace('/\s*,\s*/', ',', trim($dn))); }

    private function members() {
        if ($this->members === null) {
            $this->members = array();
            if ($l = $this->conn()) {
                $s = @\Ltb\PhpLDAP::ldap_read($l, $this->group, "(objectClass=*)", array($this->memberAttr));
                $e = $s ? \Ltb\PhpLDAP::ldap_get_entries($l, $s) : array("count" => 0);
                foreach (($e[0][$this->memberAttr] ?? array()) as $k => $v) { if ($k !== "count") { $this->members[$this->key($v)] = true; } }
            }
        }
        return $this->members;
    }

    public function isDisabled($dn) { return !$this->native() and isset($this->members()[$this->key($dn)]); }

    public function disableAccount($ldap, $dn) : bool {
        if ($this->native()) { return parent::disableAccount($ldap, $dn); }
        if (!@\Ltb\PhpLDAP::ldap_mod_replace($ldap, $dn, array("pwdAccountLockedTime" => array(self::FOREVER)))) { return false; }
        if (!$this->isDisabled($dn) and !@\Ltb\PhpLDAP::ldap_mod_add($ldap, $this->group, array($this->memberAttr => array($dn)))) {
            error_log("Disable: $dn locked but not added to " . $this->group . ": " . \Ltb\PhpLDAP::ldap_error($ldap));
            return false;
        }
        $this->syncUid($ldap, $dn, true);
        $this->members = null;
        return true;
    }

    public function enableAccount($ldap, $dn) : bool {
        if ($this->native()) { return parent::enableAccount($ldap, $dn); }
        if ($this->isDisabled($dn)) {
            $m = $this->members(); $dnkey = $this->key($dn); $groupkey = $this->key($this->group);
            $others = array_filter(array_keys($m), function ($k) use ($dnkey, $groupkey) { return $k !== $dnkey and $k !== $groupkey; });
            if (count($others) == 0) {
                # groupOfNames needs a member: the group's own DN stands in while it is empty
                $ok = @\Ltb\PhpLDAP::ldap_modify_batch($ldap, $this->group, array(
                    array("attrib" => $this->memberAttr, "modtype" => LDAP_MODIFY_BATCH_ADD, "values" => array($this->group)),
                    array("attrib" => $this->memberAttr, "modtype" => LDAP_MODIFY_BATCH_REMOVE, "values" => array($dn))));
                if (!$ok and isset($m[$groupkey])) { $ok = @\Ltb\PhpLDAP::ldap_mod_del($ldap, $this->group, array($this->memberAttr => array($dn))); }
            } else {
                $ok = @\Ltb\PhpLDAP::ldap_mod_del($ldap, $this->group, array($this->memberAttr => array($dn)));
            }
            if (!$ok) { error_log("Enable: could not remove $dn from " . $this->group . ": " . \Ltb\PhpLDAP::ldap_error($ldap)); return false; }
            $this->syncUid($ldap, $dn, false);
            $this->members = null;
        }
        $s = @\Ltb\PhpLDAP::ldap_read($ldap, $dn, "(objectClass=*)", array("pwdAccountLockedTime"));
        $e = $s ? \Ltb\PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
        if (($e[0]["pwdaccountlockedtime"][0] ?? "") === self::FOREVER) {
            return (bool) @\Ltb\PhpLDAP::ldap_mod_del($ldap, $dn, array("pwdAccountLockedTime" => array()));
        }
        return true;
    }

    public function isAccountEnabled($entry) : bool {
        if ($this->native()) { return parent::isAccountEnabled($entry); }
        return !$this->isDisabled($entry["dn"] ?? "");
    }

    # a disabled account is "disabled", not "locked"
    public function isLocked($entry, $pwdPolicyConfiguration) : bool {
        if (!$this->native() and $this->isDisabled($entry["dn"] ?? "")) { return false; }
        return parent::isLocked($entry, $pwdPolicyConfiguration);
    }

    public function unlockAccount($ldap, $dn) : bool {
        if (!$this->native() and $this->isDisabled($dn)) { error_log("Unlock refused: $dn is disabled (use Enable)"); return false; }
        return parent::unlockAccount($ldap, $dn);
    }
}
