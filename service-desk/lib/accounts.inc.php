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
?>
