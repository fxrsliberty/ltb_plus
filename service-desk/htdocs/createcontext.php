<?php
/*
 * Create a container (organizational unit) inside an existing people or group container.
 * Containers inside a container count as contexts of the same kind at once (lib/contexts.inc.php).
 */
$result = "";
$form = array("name" => "", "description" => "", "parent" => "", "holds" => "people");
require_once("../lib/contexts.inc.php");
[$ldap, $connect_result] = $ldapInstance->connect();
$result = $ldap ? "" : $connect_result;

$parents = array();
if ($ldap) {
    foreach (contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people") as $d => $l) { $parents[$d] = $l . " (" . $messages['createtype_person'] . ")"; }
    foreach (contexts_for($ldap, $ldap_base, $ldap_group_filter, array(), "groups") as $d => $l) { $parents[$d] = $l . (isset($parents[$d]) ? "" : " (" . $messages['createtype_group'] . ")"); }
    asort($parents, SORT_NATURAL | SORT_FLAG_CASE);
    # the top of the directory: a new main branch, marked for what it will hold (businessCategory people /
    # groups) so the create forms offer it before anything is in it
    $parents = array($ldap_base => $messages['contextroot']) + $parents;
}

if ($ldap and ($_POST["action"] ?? "") === "createcontext") {
    foreach ($form as $k => $v) { $form[$k] = trim($_POST[$k] ?? ""); }
    $parent = context_allowed($form["parent"], $parents);
    if (!preg_match('/^[A-Za-z0-9][A-Za-z0-9 ._-]*$/', $form["name"])) {
        $result = "contextnameinvalid";
    } elseif ($parent === null) {
        $result = "groupbranchinvalid";
    } else {
        $dn = "ou=" . ldap_escape($form["name"], "", LDAP_ESCAPE_DN) . "," . $parent;
        $entry = array("objectclass" => array("top", "organizationalUnit"), "ou" => array($form["name"]));
        if ($form["description"] !== "") { $entry["description"] = array($form["description"]); }
        $is_root = strtolower(preg_replace('/\s*,\s*/', ',', $parent)) === strtolower(preg_replace('/\s*,\s*/', ',', $ldap_base));
        if ($is_root) { $entry["businesscategory"] = array(in_array($form["holds"], array("people", "groups"), true) ? $form["holds"] : "people"); }
        $s = @ldap_read($ldap, $dn, "(objectClass=*)", array("1.1"));
        if ($s and ldap_count_entries($ldap, $s) > 0) { $result = "contextexists"; }
        elseif (!@ldap_add($ldap, $dn, $entry)) { $result = "contextcreatefailed"; error_log("Create container $dn failed: " . ldap_error($ldap)); }
        else { $result = "contextcreateok"; }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "createcontext", $result, $form["description"]); }
        if ($result === "contextcreateok") {
            header("Location: index.php?page=createcontext&contextresult=contextcreateok&created=" . urlencode(context_label($dn, $ldap_base))
                   . "&createddn=" . urlencode($dn) . "&parent=" . urlencode($parent));
            exit;
        }
    }
}
if (($_GET["contextresult"] ?? "") === "contextcreateok") { $result = "contextcreateok"; }
if ($form["parent"] === "" and !empty($_GET["parent"])) { $form["parent"] = context_allowed((string) $_GET["parent"], $parents) ?? ""; }
$smarty->assign("form", $form);
$smarty->assign("root_dn", $ldap_base);
$smarty->assign("parents", $parents);
$smarty->assign("contextresult", $result);
$smarty->assign("created_label", (string) ($_GET["created"] ?? ""));
$smarty->assign("created_dn", (string) ($_GET["createddn"] ?? ""));
$smarty->assign("page_title", "createentry");
$result = in_array($result, array("ldaperror")) ? $result : "";
?>
