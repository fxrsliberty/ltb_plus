<?php
/*
 * Create a group (group management)
 */

$result = "";
$dn = "";
$action = isset($_POST["action"]) ? $_POST["action"] : "displayform";
$form = array("name" => "", "description" => "", "branch" => "", "firstmember" => "");

require_once("../lib/hook.inc.php");

[$ldap, $connect_result] = $ldapInstance->connect();
$result = $ldap ? "" : $connect_result;

# Branches a group may be created in: configured list, or the group base
$branches = array();
foreach (($create_group_branches ?? array()) as $bdn => $label) { $branches[$bdn] = $label; }
if (empty($branches) and $ldap and ($create_branch_type ?? "") === "contexts") {
    require_once("../lib/contexts.inc.php");
    $branches = contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups");
}
if (empty($branches)) { $branches[$ldap_group_base] = $ldap_group_base; }

if ($ldap and $action == "creategroup") {

    foreach ($form as $k => $v) { $form[$k] = trim($_POST[$k] ?? ""); }

    $name_attr = $attributes_map['fullname']['attribute'];
    $desc_attr = $attributes_map['description']['attribute'];
    $member_attr = $ldap_group_member_attribute;
    $placeholder = $ldap_group_placeholder_member ?? "";

    if ($form["name"] === "" or !preg_match($create_group_name_pattern ?? '/^[A-Za-z0-9][A-Za-z0-9._-]*$/', $form["name"])) {
        $result = "groupnameinvalid";
    } elseif (!array_key_exists($form["branch"], $branches)) {     # only offered contexts
        $result = "groupbranchinvalid";
    } elseif ($form["firstmember"] !== "" and !account_dn_ok($ldapInstance, $form["firstmember"])) {
        $result = "noentriesfound";
    } elseif ($form["firstmember"] === "" and $placeholder === "" and in_array("groupofnames", array_map("strtolower", $create_group_objectclass))) {
        $result = "groupneedsmember";
    } else {
        # The name must be free in the whole group search, not only in the branch
        $taken = ldap_search($ldap, $ldap_group_base, "(&".$ldap_group_filter."(".$name_attr."=".ldap_escape($form["name"], "", LDAP_ESCAPE_FILTER)."))", array("1.1"));
        if ($taken and ldap_count_entries($ldap, $taken) > 0) {
            $result = "groupnametaken";
        }
    }

        if ($result === "") {
        $dn = $name_attr."=".ldap_escape($form["name"], "", LDAP_ESCAPE_DN).",".$form["branch"];
        $entry = array("objectclass" => $create_group_objectclass, $name_attr => array($form["name"]));
        if ($form["description"] !== "") { $entry[$desc_attr] = array($form["description"]); }
        $members = array();
        $ocs = array_map("strtolower", $create_group_objectclass);
        $needs = in_array("groupofnames", $ocs) or in_array("groupofuniquenames", $ocs);
        if ($placeholder !== "" and $needs) { $members[] = $placeholder; }
        if ($form["firstmember"] !== "") { $members[] = $form["firstmember"]; }
        if ($members) { $entry[$member_attr] = $members; }
        if ($form["firstmember"] !== "" and in_array("posixgroup", $ocs)) {
            require_once("../lib/groupmembers.inc.php");
            $u = group_member_value($ldap, "memberUid", $form["firstmember"], $attributes_map['identifier']['attribute'] ?? 'uid');
            if ($u !== "") { $entry["memberUid"] = array($u); }
        }

        # Group number: one above the highest in use (never below the minimum); a before-hook may set its own
        if ($create_group_gidnumber ?? false) {
            $gid_attr = $attributes_map['gidnumber']['attribute'] ?? 'gidNumber';
            require_once("../lib/numbering.inc.php");
            $num = numbering_take($ldap, ($numbering_base ?? "") ? "cn=groups," . $numbering_base : "", $gid_attr,
                                  intval($create_group_gidnumber_min ?? 2000000), intval($create_group_gidnumber_max ?? 2999999),
                                  ($create_group_gidnumber_base ?? "") ?: $ldap_base);
            if ($num === "") { $result = "posixrangefull"; }
            $entry[$gid_attr] = array($num);
        }

        list($prehook_return, $prehook_message, $dn, $entry) =
            hook($hook_config['createGroup']['before'] ?? null, 'createGroup', "", array("dn" => $dn, "entry" => $entry));

        if ($result !== "") {
            error_log("Create group: $result");
        } elseif ($prehook_return > 0 and !($hook_config['createGroup']['before']['ignoreError'] ?? false)) {
            $result = "hookerror";
        } elseif (!@ldap_add($ldap, $dn, $entry)) {
            error_log("LDAP - create group failed for $dn: ".ldap_error($ldap));
            $result = "groupcreatefailed";
        } else {
            $result = "groupcreateok";
            hook($hook_config['createGroup']['after'] ?? null, 'createGroup', "", array("dn" => $dn, "entry" => $entry));
        }
        if ($audit_log_file) {
            auditlog($audit_log_file, $dn, $audit_admin, "creategroup", $result, $form["description"]);
        }
        if ($result === "groupcreateok") {
            header('Location: index.php?page=display&dn='.urlencode($dn).'&groupresult=groupcreateok');
            exit;
        }
    }
}

if ($form["branch"] === "" and !empty($_GET["branch"])) {
    require_once("../lib/contexts.inc.php");
    $form["branch"] = context_allowed((string) $_GET["branch"], $branches) ?? "";
}
$smarty->assign("form", $form);
$smarty->assign("branches", $branches);
$smarty->assign("groupresult", $result);
$smarty->assign("placeholder_set", ($ldap_group_placeholder_member ?? "") !== "");
$smarty->assign("page_title", "createentry");
$result = in_array($result, array("ldaperror")) ? $result : "";
?>
