<?php
/*
 * Delete a group (group management). POST only, from the group page.
 */

$result = "";
$dn = $_POST["dn"] ?? "";

require_once("../lib/hook.inc.php");

if ($_SERVER["REQUEST_METHOD"] !== "POST" or $dn === "") {
    $result = "dnrequired";
} else {
    [$ldap, $result] = $ldapInstance->connect();
    if ($ldap) {
        $result = "";
        $protected = false;
        foreach (array_merge($ldap_group_nodelete ?? array(), $ldap_group_addonly ?? array(), array_filter(array($admin_group ?? "", $operators_group ?? ""))) as $g) {
            if (strcasecmp(trim($g), $dn) === 0) { $protected = true; }
        }
        if (!$ldapInstance->matchDn($dn, $dnAttribute, $ldap_group_filter, $ldap_group_base, $ldap_scope)) {
            $result = "noentriesfound";
        } elseif ($protected) {
            $result = "groupprotected";
        } else {
            # Never while an account uses the group as its primary group
            $gid_attr = $attributes_map['gidnumber']['attribute'] ?? 'gidNumber';
            $g = ldap_read($ldap, $dn, "(objectClass=*)", array($gid_attr));
            $ge = $g ? ldap_get_entries($ldap, $g) : array("count" => 0);
            $gid = $ge[0][strtolower($gid_attr)][0] ?? "";
            if ($gid !== "") {
                $u = ldap_search($ldap, $ldap_base, "(&".$ldap_user_filter."(".$gid_attr."=".ldap_escape($gid, "", LDAP_ESCAPE_FILTER)."))", array("1.1"));
                if ($u and ldap_count_entries($ldap, $u) > 0) { $result = "groupisprimary"; }
            }
        }
        if ($result === "") {
            list($prehook_return, $prehook_message, $dn) =
                hook($hook_config['deleteGroup']['before'] ?? null, 'deleteGroup', "", array("dn" => $dn));
            if ($prehook_return > 0 and !($hook_config['deleteGroup']['before']['ignoreError'] ?? false)) {
                $result = "hookerror";
            } elseif (($department_groups_base ?? "") !== "" and !(function () use ($ldap, $dn, $department_groups_base) {
                require_once("../lib/departments.inc.php");
                if (department_group_name($dn, $department_groups_base) === "") { return true; }
                $s = @ldap_read($ldap, $dn, "(objectClass=*)", array("member"));
                $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
                foreach (($e[0]["member"] ?? array()) as $k => $m) { if ($k !== "count") { department_sync($ldap, $m, $dn, false, $department_groups_base); } }
                return true;
            })()) {
                $result = "groupdeletefailed";
            } elseif (!@ldap_delete($ldap, $dn)) {
                error_log("LDAP - delete group failed for $dn: ".ldap_error($ldap));
                $result = "groupdeletefailed";
            } else {
                $result = "groupdeleteok";
                hook($hook_config['deleteGroup']['after'] ?? null, 'deleteGroup', "", array("dn" => $dn));
            }
            if ($audit_log_file) {
                auditlog($audit_log_file, $dn, $audit_admin, "deletegroup", $result, $_POST["comment"] ?? "");
            }
        }
    }
}
if (($_POST["returnto"] ?? "") === "directorytree") {
    header('Location: index.php?page=directorytree&dn='.urlencode($dn).'&groupresult='.urlencode($result));
} elseif ($result === "groupdeleteok") {
    header('Location: index.php?page=searchallgroups&groupresult=groupdeleteok');
} else {
    header('Location: index.php?page=display&dn='.urlencode($dn).'&groupresult='.urlencode($result));
}
exit;
?>
