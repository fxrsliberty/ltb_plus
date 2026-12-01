<?php
/*
 * Move a container or a group to another location (one LDAP rename with a new parent: everything inside a
 * container moves along; the directory's referential integrity rewrites member values, memberOf follows).
 *
 * Never moved: the directory base, and any entry the configuration names -- or a container holding one --
 * (people / group branches, numbering, departments, admin / settings / operators / disabled / primary /
 * default groups, protected groups): their DN is written in settings files and would silently stop working.
 * Applications outside Service Desk that name a DN in their own settings are not known here: the page says so.
 */

function move_norm($d) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $d))); }
function move_is_under($d, $parent) { $d = move_norm($d); $p = move_norm($parent); return $p !== "" and substr($d, -strlen("," . $p)) === "," . $p; }
function move_parent($dn) { $p = ldap_explode_dn($dn, 0); unset($p["count"]); array_shift($p); return implode(",", $p); }

/** DNs the configuration names (from the settings in scope) */
function move_configured_dns() {
    global $ldap_base, $ldap_user_base, $ldap_group_base, $numbering_base, $department_groups_base, $admin_group,
           $settings_group, $disabled_accounts_group, $create_primary_group, $create_default_groups,
           $ldap_group_nodelete, $ldap_group_addonly, $ldap_login_filter, $operators_group;
    $d = array($ldap_base, $ldap_user_base ?? "", $ldap_group_base ?? "", $numbering_base ?? "", $department_groups_base ?? "",
               $admin_group ?? "", $settings_group ?? "", $disabled_accounts_group ?? "", $create_primary_group ?? "", $operators_group ?? "");
    foreach (array($create_default_groups ?? array(), $ldap_group_nodelete ?? array(), $ldap_group_addonly ?? array()) as $list) {
        foreach ((array) $list as $x) { $d[] = $x; }
    }
    # groups named in the sign-in filter (e.g. the operators group)
    if (preg_match_all('/memberOf=([^)]+)/i', (string) ($ldap_login_filter ?? ""), $m)) { foreach ($m[1] as $x) { $d[] = $x; } }
    return array_values(array_filter(array_map('trim', $d), 'strlen'));
}

/** "" when $dn may be moved, else the message key saying why not */
function move_blocked($dn) {
    foreach (move_configured_dns() as $c) {
        if (move_norm($c) === move_norm($dn) or move_is_under($c, $dn)) { return "moveprotected"; }
    }
    return "";
}

/** offered new parents: the allowed $targets minus the entry itself and everything below it */
function move_targets($dn, array $targets) {
    $out = array();
    foreach ($targets as $t => $label) {
        if (move_norm($t) === move_norm($dn) or move_is_under($t, $dn)) { continue; }
        $out[$t] = $label;
    }
    return $out;
}

/** move $dn below $newparent; returns array(ok, new dn, error text) */
function move_entry($ldap, $dn, $newparent) {
    $rdn = ldap_explode_dn($dn, 0)[0];
    if (!@ldap_rename($ldap, $dn, $rdn, $newparent, true)) { return array(false, $dn, ldap_error($ldap)); }
    return array(true, $rdn . "," . $newparent, "");
}
?>
