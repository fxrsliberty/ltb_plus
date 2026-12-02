<?php
/*
 * Directory Tree (read): children of a container, or one entry's attributes (memberOf included: it is
 * computed by the directory and only returned when asked for by name). Signed-in operators,
 * entries below $ldap_base only. Passwords are never returned; binary values are reported by size.
 *   op=children&dn=<container>   ->  {entries: [{dn, label, kind, children}]}
 *   op=entry&dn=<entry>          ->  {dn, kind, link, edit, delete, deletenote, attributes: [{name, values, note}]}
 *   delete: the page that deletes this entry (POST dn), where that feature is allowed; deletenote: why the
 *   entry cannot be deleted here (the button is shown disabled with that reason)
 */
$data = array();
$op = $_POST["op"] ?? "";
$dn = trim($_POST["dn"] ?? "");
if (!($use_directorytree ?? false)) { $data["error"] = "featurenotenabled"; return; }
$under = function ($d) use ($ldap_base) {
    $d = strtolower(preg_replace('/\s*,\s*/', ',', trim($d))); $b = strtolower(preg_replace('/\s*,\s*/', ',', $ldap_base));
    return $d === $b or substr($d, -strlen(",$b")) === ",$b";
};
if ($dn === "") { $dn = $ldap_base; }
if (!$under($dn)) { $data["error"] = "noentriesfound"; return; }
# hidden subtrees: the numbering counters always, plus any listed in $directorytree_hidden
$tree_hidden = array_filter(array_merge(($numbering_base ?? "") !== "" ? array($numbering_base) : array(), $directorytree_hidden ?? array()));
$is_hidden = function ($d) use ($tree_hidden) {
    $d = strtolower(preg_replace('/\s*,\s*/', ',', trim($d)));
    foreach ($tree_hidden as $h) {
        $h = strtolower(preg_replace('/\s*,\s*/', ',', trim($h)));
        if ($d === $h or substr($d, -strlen(",$h")) === ",$h") { return true; }
    }
    return false;
};
if ($is_hidden($dn)) { $data["error"] = "noentriesfound"; return; }
[$ldap, $r] = $ldapInstance->connect();
if (!$ldap) { $data["error"] = "ldaperror"; return; }

function tree_kind($oc) {
    $oc = array_map('strtolower', $oc);
    if (array_intersect($oc, array("groupofnames", "groupofuniquenames", "groupofmembers", "posixgroup"))) { return "group"; }
    if (array_intersect($oc, array("inetorgperson", "posixaccount", "person"))) { return "person"; }
    if (array_intersect($oc, array("organizationalunit", "organization", "dcobject", "domain"))) { return "container"; }
    if (in_array("pwdpolicy", $oc)) { return "policy"; }
    return "other";
}
function tree_values($a) { $v = array(); foreach ($a as $k => $x) { if ($k !== "count") { $v[] = $x; } } return $v; }

if ($op === "children") {
    $s = @ldap_list($ldap, $dn, "(objectClass=*)", array("objectClass", "hasSubordinates"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    $out = array();
    for ($i = 0; $i < $e["count"]; $i++) {
        if ($is_hidden($e[$i]["dn"])) { continue; }
        $rdn = ldap_explode_dn($e[$i]["dn"], 0);
        $out[] = array("dn" => $e[$i]["dn"], "label" => $rdn[0],
                       "kind" => tree_kind(tree_values($e[$i]["objectclass"] ?? array())),
                       "children" => strtoupper($e[$i]["hassubordinates"][0] ?? "FALSE") === "TRUE");
    }
    usort($out, function ($a, $b) {
        $o = array("container" => 0, "group" => 1, "person" => 2, "policy" => 3, "other" => 4);
        return ($o[$a["kind"]] <=> $o[$b["kind"]]) ?: strnatcasecmp($a["label"], $b["label"]);
    });
    $data["entries"] = $out;
} elseif ($op === "entry") {
    $s = @ldap_read($ldap, $dn, "(objectClass=*)", array("*", "memberOf", "createTimestamp", "modifyTimestamp", "creatorsName", "modifiersName", "structuralObjectClass", "hasSubordinates"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    if ($e["count"] != 1) { $data["error"] = "noentriesfound"; return; }
    $hidden = array("userpassword", "pwdhistory", "sambantpassword", "sambalmpassword", "unicodepwd");
    $has_children = strtoupper($e[0]["hassubordinates"][0] ?? "FALSE") === "TRUE";
    $attrs = array();
    for ($i = 0; $i < $e[0]["count"]; $i++) {
        $name = $e[0][$i]; if (strtolower($name) === "hassubordinates") { continue; }
        $vals = tree_values($e[0][$name]); $note = ""; $sizes = array();
        if (in_array(strtolower($name), $hidden)) { $vals = array(); $note = "set"; }
        else {
            foreach ($vals as $k => $v) {
                if (!mb_check_encoding($v, 'UTF-8') or preg_match('/[\x00-\x08\x0e-\x1f]/', $v)) { $vals[$k] = ""; $note = "binary"; $sizes[] = strlen($v); }
            }
            if ($note === "binary") { $vals = array(); $note = "binary:" . implode(",", $sizes); $sizes = array(); }
        }
        $attrs[] = array("name" => $name, "values" => $vals, "note" => $note);
    }
    usort($attrs, function ($a, $b) { return strcasecmp($a["name"], $b["name"]); });
    $kind = tree_kind(tree_values($e[0]["objectclass"] ?? array()));
    $link = ($kind === "person" or $kind === "group") ? "index.php?page=display&dn=" . urlencode($e[0]["dn"]) : "";
    # Edit opens the same form as Create entry, for the kinds it covers and only where that feature is allowed
    $ocs = array_map('strtolower', tree_values($e[0]["objectclass"] ?? array()));
    $edit = "";
    # a person's Edit lands on the account page (edit, rename, photo, password and lock tools in one place)
    if ($kind === "person" and ($use_update ?? false)) { $edit = "index.php?page=display&dn=" . urlencode($e[0]["dn"]); }
    if ($kind === "group" and ($use_groupmanagement ?? false) and ($use_creategroup ?? false)) { $edit = "index.php?page=updategroup&dn=" . urlencode($e[0]["dn"]); }
    if (in_array("organizationalunit", $ocs) and ($use_createcontext ?? false) and ($create_branch_type ?? "") === "contexts") { $edit = "index.php?page=updatecontext&dn=" . urlencode($e[0]["dn"]); }
    # Delete, where the matching feature is allowed: a person (Delete account), a group (group management),
    # an empty container (containers feature); the branches the configuration names are never deleted here
    $delete = ""; $deletenote = "";
    $same = function ($a, $b) { $n = function ($d) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $d))); }; return $a !== "" and $b !== "" and $n($a) === $n($b); };
    if ($kind === "person" and ($use_delete ?? false)) {
        $delete = "delete";
        # never your own account, never the last administrator (the Delete page refuses them as well)
        $p = account_protection($ldapInstance, $directory, $e[0]["dn"]);
        if ($p !== "") { $deletenote = account_protection_message($p, "selfdeleteforbidden"); }
    }
    if ($kind === "group" and ($use_groupmanagement ?? false) and ($use_deletegroup ?? false)) {
        $delete = "deletegroup";
        foreach (array_merge($ldap_group_nodelete ?? array(), $ldap_group_addonly ?? array(), array_filter(array($admin_group ?? "", $operators_group ?? ""))) as $g) { if ($same($g, $e[0]["dn"])) { $deletenote = "groupprotected"; } }
    }
    if (in_array("organizationalunit", $ocs) and ($use_createcontext ?? false) and ($create_branch_type ?? "") === "contexts") {
        $delete = "deletecontext";
        foreach (array($ldap_base, $ldap_user_base ?? "", $ldap_group_base ?? "", $numbering_base ?? "", $department_groups_base ?? "") as $p) { if ($same($p, $e[0]["dn"])) { $deletenote = "contextprotected"; } }
        if ($deletenote === "" and $has_children) { $deletenote = "contextnotempty"; }
    }
    $data = array("dn" => $e[0]["dn"], "kind" => $kind, "link" => $link, "edit" => $edit,
                  "delete" => $delete, "deletenote" => $deletenote !== "" ? ($messages[$deletenote] ?? $deletenote) : "", "attributes" => $attrs);
} else {
    $data["error"] = "badrequest";
}
?>
