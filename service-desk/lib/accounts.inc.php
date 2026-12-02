<?php
/*
 * Which accounts the person pages (account page, Edit, password, lock, disable, delete, photo ...) act on:
 * every account where Create entry may create one -- the user branch, and the other branches holding
 * people (service accounts, main branches made for people, branches a plugin fills) -- never Service Desk's
 * own sign-in account.
 */
require_once(__DIR__ . "/contexts.inc.php");

function account_dn_ok($ldapInstance, $dn) {
    global $dnAttribute, $ldap_user_filter, $ldap_user_base, $ldap_scope, $ldap_base, $ldap_binddn, $create_person_filter;
    $n = function ($d) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $d))); };
    if ($dn === "" or $n($dn) === $n($ldap_binddn ?? "")) { return false; }
    if ($ldapInstance->matchDn($dn, $dnAttribute, $ldap_user_filter, $ldap_user_base, $ldap_scope)) { return true; }
    [$ldap, $r] = $ldapInstance->connect();
    if (!$ldap) { return false; }
    $p = ldap_explode_dn($dn, 0); if (!$p) { return false; } unset($p["count"]); array_shift($p);
    $ctx = contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people");
    if (context_allowed(implode(",", $p), $ctx) === null) { return false; }
    return $ldapInstance->matchDn($dn, $dnAttribute, $ldap_user_filter, $ldap_base, "sub");
}
/*
 * Self-protection for Disable, Lock and Delete: may the signed-in person take this account out of use?
 *   "self"       -- it is the signed-in person's own account (by DN)
 *   "lastadmin"  -- it is the last member of the administrators group ($admin_group) still in use
 *   "unreadable" -- the administrators group could not be read (search error, entry not found, no right to
 *                   read its members): the check cannot be made, so the action is refused
 *   ""           -- allowed
 * Members of the administrators group that are not people (a placeholder, a nested group), members that are
 * disabled and members that are permanently locked (pwdAccountLockedTime 000001010000Z, ppolicy's permanent
 * value -- the same definition as Lock and the nightly ltb-toolbox-check) do not count. A temporary lockout
 * after failed binds (a real time that expires per pwdLockoutDuration) still counts as an administrator.
 * Without an administrators group configured only the "self" check applies.
 */
function account_protection($ldapInstance, $directory, $dn) {
    global $admin_group, $ldap_group_member_attribute, $ldap_user_filter;
    $n = function ($d) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $d))); };
    $me = (session_status() === PHP_SESSION_ACTIVE) ? ($_SESSION["userdn"] ?? "") : "";
    if ($dn !== "" and $me !== "" and $n($me) === $n($dn)) { return "self"; }
    if (empty($admin_group) or $dn === "") { return ""; }
    [$ldap, $r] = $ldapInstance->connect();
    if (!$ldap) { return "unreadable"; }
    $attr = strtolower($ldap_group_member_attribute ?? "member");
    $s = @ldap_read($ldap, $admin_group, "(objectClass=*)", array($attr));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    # not found, an error, or the members not readable (groupOfNames always has one: a missing attribute
    # means no right to read it)
    if (($e["count"] ?? 0) < 1 or !isset($e[0][$attr])) {
        error_log("Self-protection: cannot read $attr of the administrators group $admin_group: " . ldap_error($ldap));
        return "unreadable";
    }
    $members = array();
    foreach ($e[0][$attr] as $k => $v) { if ($k !== "count") { $members[] = $v; } }
    $target = $n($dn); $in = false; $others = array();
    foreach ($members as $m) { if ($n($m) === $target) { $in = true; } else { $others[] = $m; } }
    if (!$in) { return ""; }
    $active = function ($m) use ($ldap, $directory, $ldap_user_filter) {
        $s = @ldap_read($ldap, $m, $ldap_user_filter ?: "(objectClass=*)", array_merge(array("*", "pwdAccountLockedTime"), $directory->getOperationalAttributes()));
        $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
        if (($e["count"] ?? 0) < 1) { return false; }       # not a person (placeholder, group) or gone
        if (account_locked_forever($e[0])) { return false; } # permanently locked: out of use, like disabled
        return $directory->isAccountEnabled($e[0]);
    };
    if (!$active($dn)) { return ""; }                         # already out of use: not one of the remaining administrators
    foreach ($others as $m) { if ($active($m)) { return ""; } }
    return "lastadmin";
}
# permanently locked: pwdAccountLockedTime holds ppolicy's permanent value (Lock, Disable with a disabled-accounts
# group); a real time is a temporary lockout that expires
function account_locked_forever($entry) {
    foreach (($entry["pwdaccountlockedtime"] ?? array()) as $k => $v) { if ($k !== "count" and $v === "000001010000Z") { return true; } }
    return false;
}
# the message key for a refusal: $own for the own account, else the last administrator / unreadable group
function account_protection_message($protect, $own) {
    return $protect === "self" ? $own : ($protect === "unreadable" ? "admingroupunreadable" : "lastadminforbidden");
}
?>
