<?php
/*
 * Edit a group: the description and its location (Move to another group branch; never a group the
 * configuration names, see lib/move.inc.php). Name and Linux group number are read-only; members are
 * managed on the group's page.
 */
$result = "";
$dn = (string) ($_POST["dn"] ?? ($_GET["dn"] ?? ""));
$form = array("name" => "", "description" => "", "branch" => "", "firstmember" => "");
require_once("../lib/contexts.inc.php");
require_once("../lib/move.inc.php");
[$ldap, $connect_result] = $ldapInstance->connect();
$result = $ldap ? "" : $connect_result;
$desc_attr = strtolower($attributes_map['description']['attribute'] ?? 'description');
$name_attr = strtolower($attributes_map['fullname']['attribute'] ?? 'cn');

$read = function () use (&$ldap, &$dn, $ldap_group_filter, $desc_attr, $name_attr) {
    $s = @ldap_read($ldap, $dn, $ldap_group_filter, array($name_attr, $desc_attr, "gidNumber", "member", "uniqueMember", "memberUid"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    return $e["count"] == 1 ? $e[0] : null;
};
$g = ($ldap and $dn !== "") ? $read() : null;
if ($ldap and $g === null) { $result = "noentriesfound"; }

if ($g !== null and ($_POST["action"] ?? "") === "updategroup") {
    if (empty($_SESSION["form_token"]) or !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
        $result = "settingsexpiredform";
    } else {
        $new = trim((string) ($_POST["description"] ?? ""));
        $ok = @ldap_mod_replace($ldap, $dn, array($desc_attr => $new === "" ? array() : array($new)));
        $result = $ok ? "groupupdateok" : "groupupdatefailed";
        if (!$ok) { error_log("Edit group $dn failed: " . ldap_error($ldap)); }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "updategroup", $result, $new); }
        if ($ok) { $g = $read(); }
        $to = trim((string) ($_POST["move_to"] ?? ""));
        if ($ok and $to !== "" and move_norm($to) !== move_norm(move_parent($dn))) {
            $to = context_allowed($to, move_targets($dn, contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups")));
            if ($to === null) { $result = "movenotallowed"; }
            elseif (($why = move_blocked($dn)) !== "") { $result = $why; }
            else {
                $old = $dn;
                [$moved, $newdn, $err] = move_entry($ldap, $dn, $to);
                $result = $moved ? "groupmoved" : "movefailed";
                if (!$moved) { error_log("Move group $dn to $to failed: $err"); } else { $dn = $newdn; $g = $read(); }
                if ($audit_log_file) { auditlog($audit_log_file, $old, $audit_admin, "movegroup", $result, $moved ? "to $to" : $err); }
            }
        }
    }
}
if ($g !== null) {
    $form["name"] = $g[$name_attr][0] ?? "";
    $form["description"] = $g[$desc_attr][0] ?? "";
    $pp = ldap_explode_dn($dn, 0); unset($pp["count"]); array_shift($pp);
    $smarty->assign("edit_location", context_label(implode(",", $pp), $ldap_base));
    $smarty->assign("edit_parent", implode(",", $pp));
    $mblocked = move_blocked($dn);
    $smarty->assign("move_targets", $mblocked === "" ? move_targets($dn, contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups")) : array());
    $smarty->assign("move_blocked", $mblocked !== "" ? ($messages[$mblocked] ?? $mblocked) : "");
    $smarty->assign("edit_gid", $g["gidnumber"][0] ?? "");
    $n = max(intval($g["member"]["count"] ?? 0), intval($g["uniquemember"]["count"] ?? 0), intval($g["memberuid"]["count"] ?? 0));
    $smarty->assign("edit_membercount", $n);
}
$smarty->assign("dn", $dn);
$smarty->assign("form", $form);
$smarty->assign("groupresult", in_array($result, array("groupupdateok", "groupupdatefailed", "settingsexpiredform", "groupmoved", "movefailed", "movenotallowed", "moveprotected")) ? $result : "");
$smarty->assign("page_title", "editgroup");
$result = in_array($result, array("ldaperror", "noentriesfound")) ? $result : "";
if ($result === "noentriesfound") { $page = "error"; }
?>
