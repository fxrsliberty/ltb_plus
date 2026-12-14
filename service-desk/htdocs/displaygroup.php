<?php
/*
 * Display a group and its members (group management)
 * Reached from display.php when the DN is a group: $ldap is connected and $dn matched the group search.
 */

$group = array();
$members = array();
$members_count = 0;
$members_truncated = false;
$is_addonly = false;
$placeholder = $ldap_group_placeholder_member ?? "";
require_once("../lib/groupmembers.inc.php");
$member_attr = group_member_attribute($ldap, $dn, $ldap_group_member_attribute);

# Group attributes
$display_group_items = array_values(array_unique(array_merge($display_group_items, ($create_group_gidnumber ?? false) ? array("gidnumber") : array())));
$read_attrs = array($member_attr);
foreach ($display_group_items as $item) { $read_attrs[] = $attributes_map[$item]['attribute']; }
$search = ldap_read($ldap, $dn, "(objectClass=*)", $read_attrs);
$entries = $search ? ldap_get_entries($ldap, $search) : array("count" => 0);

if ($entries["count"] !== 1) {
    $result = "noentriesfound";
    $page = "error";
} else {
    $entry = $entries[0];
    foreach ($display_group_items as $item) {
        $attr = strtolower($attributes_map[$item]['attribute']);
        $values = array();
        if (isset($entry[$attr])) {
            for ($i = 0; $i < $entry[$attr]["count"]; $i++) { $values[] = $entry[$attr][$i]; }
        }
        $group[$item] = $values;
    }

    # Members: each value resolved to a display name; placeholder and blank values left out
    $member_values = array();
    if (isset($entry[strtolower($member_attr)])) {
        $m = $entry[strtolower($member_attr)];
        for ($i = 0; $i < $m["count"]; $i++) {
            $v = trim($m[$i]);
            if ($v === "" or ($placeholder and strcasecmp($v, $placeholder) === 0)) { continue; }
            $member_values[] = $v;
        }
    }
    $members_count = count($member_values);
    if ($members_count > $group_members_display_limit) {
        $member_values = array_slice($member_values, 0, $group_members_display_limit);
        $members_truncated = true;
    }
    $title_attr = $attributes_map[$search_result_title]['attribute'];
    $id_attr = $attributes_map['identifier']['attribute'] ?? 'uid';
    foreach ($member_values as $mdn) {
        $name = $mdn; $id = ""; $found = false;
        if (strcasecmp($member_attr, "memberUid") === 0) {         # a username: find the account
            $us = @ldap_search($ldap, $ldap_user_base, "(&" . $ldap_user_filter . "(" . $id_attr . "=" . ldap_escape($mdn, "", LDAP_ESCAPE_FILTER) . "))", array("1.1"));
            $ue = $us ? ldap_get_entries($ldap, $us) : array("count" => 0);
            if ($ue["count"] == 1) { $mdn = $ue[0]["dn"]; } else { $members[] = array("dn" => $mdn, "name" => $mdn, "id" => $mdn, "found" => false); continue; }
        }
        $ms = @ldap_read($ldap, $mdn, "(objectClass=*)", array($title_attr, $id_attr));
        if ($ms) {
            $me = ldap_get_entries($ldap, $ms);
            if ($me["count"] == 1) {
                $found = true;
                if (isset($me[0][strtolower($title_attr)][0])) { $name = $me[0][strtolower($title_attr)][0]; }
                if (isset($me[0][strtolower($id_attr)][0])) { $id = $me[0][strtolower($id_attr)][0]; }
            }
        }
        $members[] = array("dn" => $mdn, "name" => $name, "id" => $id, "found" => $found);
    }
    usort($members, function ($a, $b) { return strcasecmp($a["name"], $b["name"]); });

    foreach ($ldap_group_addonly ?? array() as $g) {
        if (strcasecmp(trim($g), $dn) === 0) { $is_addonly = true; }
    }
}

$smarty->assign("dn", $dn);
$smarty->assign("group_location", group_location($dn, $ldap_base));
$smarty->assign("group_member_attr", $member_attr);
$smarty->assign("group", $group);
$smarty->assign("display_group_items", $display_group_items);
$smarty->assign("members", $members);
$smarty->assign("members_count", $members_count);
$smarty->assign("members_truncated", $members_truncated);
$smarty->assign("group_members_display_limit", $group_members_display_limit);
$smarty->assign("is_addonly", $is_addonly);
$admins_only_group = in_array(strtolower(trim($dn)), array_map(function ($g) { return strtolower(trim($g)); }, array_filter(array($admin_group ?? "", $settings_group ?? ""))), true);
$smarty->assign("can_edit_members", $use_groupmembership and !($admins_only_group and !($is_admin ?? false)));
$smarty->assign("groupresult", preg_match("/^\\w+$/", $_GET["groupresult"] ?? "") ? $_GET["groupresult"] : "");

?>
