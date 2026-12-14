<?php
require_once(__DIR__ . "/../../lib/accounts.inc.php");
$data = array();

$userdn = $_POST["userdn"];
$dn = $_POST["dn"];
$checked = $_POST["checked"];

if (!$use_groupmembership) {
    $data['error'] = "featurenoteanbled";
} else {

    # Connect to LDAP
    $ldap_connection = $ldapInstance->connect();

    $ldap = $ldap_connection[0];
    $result = $ldap_connection[1];

    if ($ldap) {

        require_once("../lib/hook.inc.php");

        # User DN and Group DN match
        $user_dn_match = account_dn_ok($ldapInstance, $userdn);
        $group_dn_match = $ldapInstance->matchDn($dn, $dnAttribute, $ldap_group_filter, $ldap_group_base, $ldap_scope);
        if ( !$user_dn_match or !$group_dn_match ) {
            $data["error"] = "noentriesfound";
            error_log("LDAP - $dn or $userdn not found using the configured search settings, reject request");
        } elseif (!($is_admin ?? false) and in_array(strtolower(trim($dn)), array_map(function ($g) { return strtolower(trim($g)); }, array_filter(array($admin_group ?? "", $settings_group ?? ""))), true)) {
            # who may administer Service Desk is decided by administrators only: refused on the server for operators
            $data["error"] = "actionforbidden";
            error_log("Group $dn is the administrators group: change for $userdn refused (not an administrator)");
            if ($audit_log_file) { auditlog($audit_log_file, $userdn, $audit_admin, ($checked == "true" ? "addusertogroup" : "removeuserfromgroup"), "actionforbidden", ($checked == "true" ? "add to" : "remove from") . " group " . preg_replace('/^cn=([^,]+),.*$/i', '$1', (string) $dn) . ": administrators only"); }
        } else {

            $group_modify = false;
            $audit_action = "";
            $result = "";
            $infos = array();

            list($prehook_return, $prehook_message, $userdn, $infos) =
                hook($hook_config['updateGroupMembership']['before'] ?? null, 'updateGroupMembership', "", array("dn" => $userdn, "group_dn" => $dn, "checked" => $checked));

            if ( $prehook_return > 0 and !$hook['updateGroupMembership']['before']['ignoreError']) {
                $data["error"] = "hookerror";
                $result = "hookerror";
                error_log("Prehook failed for group membership update (group $dn and user $userdn)");
            } else {
                if (isset($infos['group_dn'])) { $dn = $infos['group_dn']; }
                if (isset($infos['checked'])) { $checked = $infos['checked']; }

                # the attribute and value that name this account in this kind of group
                require_once(__DIR__ . "/../../lib/groupmembers.inc.php");
                $gattr = group_member_attribute($ldap, $dn, $ldap_group_member_attribute);
                $uservalue = group_member_value($ldap, $gattr, $userdn, $attributes_map['identifier']['attribute'] ?? 'uid');
                if ($uservalue === "") { $uservalue = $userdn; }

                # Add-only groups: removal refused
                $addonly = false;
                foreach (($ldap_group_addonly ?? array()) as $g) { if (strcasecmp(trim($g), $dn) === 0) { $addonly = true; } }
                # Placeholder member for groups that must keep one member value
                $placeholder = group_requires_member($ldap, $dn) ? ($ldap_group_placeholder_member ?? "") : "";
                $current = array();
                if ($placeholder) {
                    $cs = ldap_read($ldap, $dn, "(objectClass=*)", array($gattr));
                    $ce = $cs ? ldap_get_entries($ldap, $cs) : array("count" => 0);
                    $ma = strtolower($gattr);
                    if ($ce["count"] == 1 and isset($ce[0][$ma])) {
                        for ($i = 0; $i < $ce[0][$ma]["count"]; $i++) { $current[] = $ce[0][$ma][$i]; }
                    }
                }
                $has_placeholder = false;
                foreach ($current as $v) { if (strcasecmp($v, $placeholder) === 0) { $has_placeholder = $v; } }

                if ($checked == "true") {
                    $group_modify = ldap_mod_add($ldap, $dn, array( $gattr => $uservalue ));
                    $audit_action = "addusertogroup";
                    if ($group_modify and $has_placeholder and !($ldap_group_placeholder_always ?? false) and strcasecmp($uservalue, $placeholder) !== 0) {
                        @ldap_mod_del($ldap, $dn, array( $gattr => $has_placeholder ));
                    }
                } else if ($checked == "false" and $addonly) {
                    $group_modify = false;
                    $data["error"] = "groupaddonlyrefused";
                    $audit_action = "removeuserfromgroup";
                    error_log("Group $dn is add-only: removal of $userdn refused");
                } else if ($checked == "false") {
                    $others = array_filter($current, function ($v) use ($uservalue, $placeholder) {
                        return strcasecmp($v, $uservalue) !== 0 and strcasecmp($v, $placeholder) !== 0; });
                    if ($placeholder and count($others) == 0 and !$has_placeholder) {
                        # last real member: swap it for the placeholder in one operation
                        $group_modify = ldap_modify_batch($ldap, $dn, array(
                            array("attrib" => $gattr, "modtype" => LDAP_MODIFY_BATCH_ADD, "values" => array($placeholder)),
                            array("attrib" => $gattr, "modtype" => LDAP_MODIFY_BATCH_REMOVE, "values" => array($uservalue))));
                    } else {
                        $group_modify = ldap_mod_del($ldap, $dn, array( $gattr => $uservalue ));
                    }
                    $audit_action = "removeuserfromgroup";
                }

                # audit comment: which group, and why a change failed (the LDAP error is read here, before the memberUid step can overwrite it)
                $audit_group = preg_replace('/^cn=([^,]+),.*$/i', '$1', (string) $dn);
                $audit_comment = ($checked == "true" ? "add to" : "remove from") . " group " . $audit_group;
                if (!$group_modify) { $audit_comment .= ": " . (isset($data["error"]) ? $data["error"] : ldap_error($ldap)); }

                # Linux group with member DNs: keep memberUid in step (older clients read usernames)
                if ($group_modify and strcasecmp($gattr, "member") === 0 and group_is_posix_with_members($ldap, $dn)) {
                    $uid = group_member_value($ldap, "memberUid", $userdn, $attributes_map['identifier']['attribute'] ?? 'uid');
                    if ($uid !== "") {
                        if ($checked == "true") { @ldap_mod_add($ldap, $dn, array("memberUid" => $uid)); }
                        elseif ($checked == "false") { @ldap_mod_del($ldap, $dn, array("memberUid" => $uid)); }
                    }
                }

                if (!$group_modify) {
                    if (!isset($data["error"])) { $data["error"] = "groupupdateerror"; }
                    $result = "groupupdateerror";
                    error_log("Modification of group $dn for user $userdn failed");
                } else {
                    $result = "groupupdatesuccess";
                    error_log("Modification of group $dn for user $userdn succeeded");
                }
            }

            if ( $result === "groupupdatesuccess" and ($department_groups_base ?? "") !== "" ) {
                require_once(__DIR__ . "/../../lib/departments.inc.php");
                department_sync($ldap, $userdn, $dn, $checked == "true", $department_groups_base);
            }
            if ( $result === "groupupdatesuccess" ) { plugin_call("group_changed", $ldap, $dn, $userdn, $checked == "true"); }
            if ( $result === "groupupdatesuccess" ) {
                list($posthook_return, $posthook_message) =
                    hook($hook_config['updateGroupMembership']['after'] ?? null, 'updateGroupMembership', "", array("dn" => $userdn, "group_dn" => $dn, "checked" => $checked));
            }

            if ($audit_log_file) {
                auditlog($audit_log_file, $userdn, $audit_admin, $audit_action, $result, $audit_comment ?? ($comment ?? ""));
            }
        }
    } else {
        $data["error"] = "ldaperror";
    }
}

?>
