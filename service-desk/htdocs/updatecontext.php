<?php
/*
 * Edit a container (organizational unit): the description, and its location (Move: everything inside
 * moves along; never a branch the configuration names, see lib/move.inc.php). The name is read-only.
 */
$result = "";
$dn = (string) ($_POST["dn"] ?? ($_GET["dn"] ?? ""));
$form = array("name" => "", "description" => "", "parent" => "");
require_once("../lib/contexts.inc.php");
require_once("../lib/move.inc.php");
[$ldap, $connect_result] = $ldapInstance->connect();
$result = $ldap ? "" : $connect_result;
$read = function () use (&$ldap, &$dn) {
    $s = @ldap_read($ldap, $dn, "(objectClass=organizationalUnit)", array("ou", "description"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    return $e["count"] == 1 ? $e[0] : null;
};
$under = function ($d) use ($ldap_base) {
    $d = strtolower(preg_replace('/\s*,\s*/', ',', trim($d))); $b = strtolower(preg_replace('/\s*,\s*/', ',', $ldap_base));
    return substr($d, -strlen(",$b")) === ",$b";
};
$c = ($ldap and $dn !== "" and $under($dn)) ? $read() : null;
if ($ldap and $c === null) { $result = "noentriesfound"; }

# where it may move: the branches of its own kind (people or groups), or the top of the directory
$move_list = function () use (&$ldap, &$dn, $ldap_base, $ldap_user_base, $ldap_group_filter, $create_person_filter, $messages) {
    $pc = contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people");
    $gc = contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups");
    $kind = context_allowed($dn, $pc) !== null ? "people" : (context_allowed($dn, $gc) !== null ? "groups" : "");
    if ($kind === "") { return array("", array()); }
    return array($kind, move_targets($dn, array($ldap_base => $messages['contextroot']) + ($kind === "people" ? $pc : $gc)));
};

if ($c !== null and ($_POST["action"] ?? "") === "updatecontext") {
    if (empty($_SESSION["form_token"]) or !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
        $result = "settingsexpiredform";
    } else {
        $new = trim((string) ($_POST["description"] ?? ""));
        $ok = @ldap_mod_replace($ldap, $dn, array("description" => $new === "" ? array() : array($new)));
        $result = $ok ? "contextupdateok" : "contextupdatefailed";
        if (!$ok) { error_log("Edit container $dn failed: " . ldap_error($ldap)); }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "updatecontext", $result, $new); }
        if ($ok) { $c = $read(); }
        # Move, when another location was chosen
        $to = trim((string) ($_POST["move_to"] ?? ""));
        if ($ok and $to !== "" and move_norm($to) !== move_norm(move_parent($dn))) {
            [$kind, $targets] = $move_list();
            $to = context_allowed($to, $targets);
            if ($to === null) { $result = "movenotallowed"; }
            elseif (($why = move_blocked($dn)) !== "") { $result = $why; }
            else {
                $old = $dn;
                [$moved, $newdn, $err] = move_entry($ldap, $dn, $to);
                $result = $moved ? "contextmoved" : "movefailed";
                if (!$moved) { error_log("Move container $dn to $to failed: $err"); }
                else {
                    $dn = $newdn;
                    # a container moved to the top keeps its kind (see Create entry > Container)
                    if (move_norm($to) === move_norm($ldap_base)) { @ldap_mod_replace($ldap, $dn, array("businesscategory" => array($kind))); }
                    $c = $read();
                }
                if ($audit_log_file) { auditlog($audit_log_file, $old, $audit_admin, "movecontext", $result, $moved ? "to $to" : $err); }
            }
        }
    }
}
if ($c !== null) {
    $form["name"] = $c["ou"][0] ?? "";
    $form["description"] = $c["description"][0] ?? "";
    $pp = ldap_explode_dn($dn, 0); unset($pp["count"]); array_shift($pp);
    $smarty->assign("edit_location", context_label(implode(",", $pp), $ldap_base));
    $smarty->assign("edit_parent", implode(",", $pp));
    [$mkind, $mtargets] = $move_list();
    $mblocked = move_blocked($dn);
    $smarty->assign("move_targets", $mblocked === "" ? $mtargets : array());
    $smarty->assign("move_blocked", $mblocked !== "" ? ($messages[$mblocked] ?? $mblocked) : "");
    # add inside this container: the kinds it may hold (the same contexts Create entry offers)
    $person_ctx = contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people");
    $group_ctx = contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups");
    $smarty->assign("add_person", context_allowed($dn, $person_ctx) !== null);
    $smarty->assign("add_group", ($use_groupmanagement ?? false) and ($use_creategroup ?? false) and context_allowed($dn, $group_ctx) !== null);
    $smarty->assign("add_container", context_allowed($dn, $person_ctx) !== null or context_allowed($dn, $group_ctx) !== null);
    # what it holds now (one level)
    $count = function ($f) use (&$ldap, $dn) { $s = @ldap_list($ldap, $dn, $f, array("1.1")); return $s ? ldap_count_entries($ldap, $s) : 0; };
    $smarty->assign("holds", array("people" => $count($create_person_filter ?? "(objectClass=inetOrgPerson)"), "groups" => $count($ldap_group_filter),
                                   "containers" => $count("(objectClass=organizationalUnit)")));
}
$smarty->assign("dn", $dn);
$smarty->assign("form", $form);
$smarty->assign("contextresult", in_array($result, array("contextupdateok", "contextupdatefailed", "settingsexpiredform", "contextmoved", "movefailed", "movenotallowed", "moveprotected")) ? $result : "");
$smarty->assign("created_label", "");
$smarty->assign("page_title", "editcontext");
$result = in_array($result, array("ldaperror", "noentriesfound")) ? $result : "";
if ($result === "noentriesfound") { $page = "error"; }
?>
