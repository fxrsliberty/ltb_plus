<?php
/*
 * Create an entry
 */

$result = "";
$dn = "";
$entry = "";
$action = "displayform";
$branch_list = "";

if (isset($_POST["action"]) and $_POST["action"]) {
    $action = $_POST["action"];
}

if ($result === "") {

    require_once("../conf/config.inc.php");
    require __DIR__ . '/../vendor/autoload.php';
    require_once("../lib/date.inc.php");
    require_once("../lib/hook.inc.php");

    # Connect to LDAP
    $ldap_connection = $ldapInstance->connect();

    $ldap = $ldap_connection[0];
    $result = $ldap_connection[1];

    if ($ldap) {

            # Create entry
            if ($action == "createentry") {

                # Get all data
                $create_attributes = array();
                foreach ($create_items as $item) {
                    $values = array();
                    $item_keys = preg_grep("/^$item(\d+)$/", array_keys($_POST));
                    foreach ($item_keys as $item_key) {
                        if (isset($_POST[$item_key]) and !empty($_POST[$item_key])) {
                            $value = $_POST[$item_key];
                            if ( $attributes_map[$item]['type'] == "date" ||  $attributes_map[$item]['type'] == "ad_date" ) {
                                $value = $directory->getLdapDate(new DateTime($_POST[$item_key]));
                            }
                            if (($name_fix_case ?? true) and in_array($item, array("firstname", "lastname"), true)) { require_once("../lib/names.inc.php"); $value = name_fix_case($value); }
                            $values[] = $value;
                        }
                    }

                    if (!empty($values)) {
                        $create_attributes[ $attributes_map[$item]['attribute'] ] = $values;
                    }
                }

                $create_attributes['objectclass'] = $create_objectclass;

                # Use macros
                foreach ($create_items_macros as $item => $macro) {
                    $value = preg_replace_callback('/%(\w+)%/',
                        function ($matches) use ($item, $create_attributes, $attributes_map) {
                            return $create_attributes[ $attributes_map[$matches[1]]['attribute'] ][0];
                        },
                        $macro);
                    error_log( "Use macro $macro for item $item: $value" );
                    $create_attributes[ $attributes_map[$item]['attribute'] ] = [$value];
                }

                # Identifier from the first and last name ($create_identifier_format)
                if (($create_identifier_format ?? "") !== "" and isset($attributes_map['identifier'])) {
                    require_once("../lib/identifier.inc.php");
                    $fa = $attributes_map['firstname']['attribute'] ?? 'givenName';
                    $la = $attributes_map['lastname']['attribute'] ?? 'sn';
                    $ia = $attributes_map['identifier']['attribute'];
                    $built = identifier_build($create_identifier_format, $create_attributes[$fa][0] ?? "", $create_attributes[$la][0] ?? "");
                    $built = $built === "" ? "" : identifier_unique($ldap, $ldap_base, $ia, $built);
                    if ($built === "") { unset($create_attributes[$ia]); }        # mandatory check reports it
                    else { $create_attributes[$ia] = array($built); }
                }

                # Linux login ($create_posix_account): number, primary group, home, shell
                if (($create_posix_account ?? false) and !$result) {
                    require_once("../lib/posix.inc.php");
                    $ia = strtolower($attributes_map['identifier']['attribute'] ?? 'uid');
                    $uidval = $create_attributes[$ia][0] ?? ($create_attributes['uid'][0] ?? "");
                    $lc = array(); foreach ($create_attributes as $k => $v) { $lc[strtolower($k)] = $v; } $create_attributes = $lc;
                    $perr = $uidval === "" ? "posixnouid" : posix_complete_entry($ldap, $create_attributes, $uidval, array(
                        "base" => $ldap_base, "min" => $create_uidnumber_min ?? 10001, "max" => $create_uidnumber_max ?? 19999,
                        "primary_group" => $create_primary_group ?? "", "home" => $create_home_pattern ?? "/home/%uid%",
                        "shell" => $create_login_shell ?? "/bin/bash",
                        "counter" => ($numbering_base ?? "") ? "cn=users," . $numbering_base : ""));
                    if ($perr) { $result = $perr; $action = "displayform"; error_log("Create: Linux login not possible ($perr)"); }
                }

                # Photo ($create_photo): checked, scaled and re-encoded before it is stored
                if ($create_photo ?? false) {
                    require_once("../lib/photo.inc.php");
                    [$jpeg, $photo_error] = photo_from_upload($_FILES["photo"] ?? null, $photo_max_bytes ?? 2000000, $photo_max_px ?? 480);
                    if ($photo_error) { $result = $photo_error; }
                    elseif ($jpeg !== null) { $create_attributes[strtolower($photo_ldap_attribute ?? "jpegPhoto")] = array($jpeg); }
                }

                # Build DN
                $dn = "";

                foreach ($create_dn_items as $dn_item) {
                    $attribute = $attributes_map[$dn_item]['attribute'];
                    if ($dn) { $dn .= "+"; }
                    $dn .= $attribute . "=" . ldap_escape($create_attributes[$attribute][0], "", LDAP_ESCAPE_DN);
                }

                if ($create_branch_type === "base") {
                    $dn .= "," . $create_base;
                } elseif ($create_branch_type === "contexts") {
                    require_once("../lib/contexts.inc.php");
                    $ok = context_allowed($_POST["create_branch"] ?? "", plugin_filter("people_branches", contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people")));
                    if ($ok === null) { $result = "groupbranchinvalid"; $action = "displayform"; error_log("Create: branch not offered"); }
                    $dn .= "," . ($ok ?? $ldap_user_base);
                } elseif ($create_branch_type === "list" || $create_branch_type === "static_list") {
                    $create_branch = $_POST["create_branch"];
                    $dn .= "," . $create_branch;
                }

                if ($result) { $action = "displayform"; $prehook_return = 0; } else
                list($prehook_return, $prehook_message, $dn, $create_attributes) =
                      hook($hook_config['createAccount']['before'] ?? null, 'createAccount', "", array("dn" => $dn, "entry" => $create_attributes));

                if ($result) {
                    error_log("Create rejected: $result");
                } elseif ( $prehook_return > 0 and !$hook['createAccount']['before']['ignoreError']) {
                    $result = "hookerror";
                } else {
                   $missing_attributes = \Ltb\Attributes::findMissingMandatoryAttributes('create', $attributes_map, $create_attributes);
                   if (!empty($missing_attributes)) {
                       error_log("LDAP - create rejected for missing mandatory attributes: " . implode(", ", $missing_attributes));
                       $result = "mandatoryattributerequired";
                       $action = "displayform";
                   } else {
                       # Create entry
                       if (!ldap_add($ldap, $dn, $create_attributes)) {
                           error_log("LDAP - create failed for $dn");
                            $result = "createfailed";
                            $action = "displayform";
                        } else {
                           $errno = ldap_errno($ldap);
                           if ( $errno ) {
                               error_log("LDAP - create error $errno (".ldap_error($ldap).") for $dn");
                               $result = "createfailed";
                               $action = "displayform";
                           } else {
                               $result = "createok";
                               $action = "displayentry";
                           }
                       }
                   }
                }

                if ( $result === "createok" and !empty($create_default_groups) ) {
                    # groups every new person joins (e.g. an "everyone" group): member, and memberUid for Linux groups
                    require_once("../lib/groupmembers.inc.php");
                    foreach ($create_default_groups as $g) {
                        $gattr = group_member_attribute($ldap, $g, $ldap_group_member_attribute);
                        $val = group_member_value($ldap, $gattr, $dn, $attributes_map['identifier']['attribute'] ?? 'uid');
                        if ($val === "" or !@ldap_mod_add($ldap, $g, array($gattr => $val))) { error_log("Create: $dn not added to $g"); continue; }
                        if (strcasecmp($gattr, "member") === 0 and group_is_posix_with_members($ldap, $g)) {
                            $u = group_member_value($ldap, "memberUid", $dn, $attributes_map['identifier']['attribute'] ?? 'uid');
                            if ($u !== "") { @ldap_mod_add($ldap, $g, array("memberUid" => $u)); }
                        }
                    }
                }
                if ( $result === "createok" ) {
                    list($posthook_return, $posthook_message) =
                          hook($hook_config['createAccount']['after'] ?? null, 'createAccount', "", array("dn" => $dn, "entry" => $create_attributes));
                }


                if ($audit_log_file) {
                    auditlog($audit_log_file, $dn, $audit_admin, "createentry", $result, $comment ?? "" );
                }

            }

            # Display form
            if ($action == "displayform") {

                # Compute lists
                $item_list = array();

                foreach ($create_items as $item) {
                    if ( $attributes_map[$item]["type"] === "static_list") {
                        $item_list[$item] = isset($attributes_static_list[$item]) ? $attributes_static_list[$item] : array();
                    }
                    if ( $attributes_map[$item]["type"] === "list") {
                        $item_list[$item] = $ldapInstance->get_list( $attributes_list[$item]["base"], $attributes_list[$item]["filter"], $attributes_list[$item]["key"], $attributes_list[$item]["value"]  );
                    }
                }

                if ( $create_branch_type === "static_list") {
                    $branch_list = $create_staticlist ? $create_staticlist : array();
                }
                if ( $create_branch_type === "contexts") {
                    require_once("../lib/contexts.inc.php");
                    $branch_list = plugin_filter("people_branches", contexts_for($ldap, $ldap_base, $create_person_filter ?? "(objectClass=inetOrgPerson)", array($ldap_user_base), "people"));
                }
                if ( $create_branch_type === "list") {
                    $branch_list = $ldapInstance->get_sorted_list( $create_list["base"], $create_list["filter"], $create_list["key"], $create_list["value"] );
                }

            }
    }
}

if ( $action == "displayentry" ) {
    $location = 'index.php?page=display&dn='.urlencode($dn).'&createresult='.$result;
    if ( isset($prehook_return) and
         isset($hook_config['createAccount']['before']['displayError']) and
         $hook_config['createAccount']['before']['displayError'] and
         $prehook_return > 0 ) {
        $location .= '&prehookcreateresult='.$prehook_message;
    }
    if ( isset($posthook_return) and
         isset($hook_config['createAccount']['after']['displayError']) and
         $hook_config['createAccount']['after']['displayError'] and
         $posthook_return > 0 ) {
        $location .= '&posthookcreateresult='.$posthook_message;
    }
    header('Location: '.$location);
}

$smarty->assign("entry", $entry);
$smarty->assign("action", $action);

$smarty->assign("item_list", $item_list ?? null);
$smarty->assign("branch_list", $branch_list ?? null);

$smarty->assign("create_items", $create_items);
$smarty->assign("form_items_shown", $create_items);
$smarty->assign("create_identifier_format", $create_identifier_format ?? "");
$smarty->assign("create_photo", $create_photo ?? false);
$smarty->assign("create_types", ($use_groupmanagement ?? false) and ($use_creategroup ?? false));
$preselect = $ldap_user_base;
if (!empty($_GET["context"]) and is_array($branch_list ?? null)) {
    require_once("../lib/contexts.inc.php");
    $preselect = context_allowed((string) $_GET["context"], $branch_list) ?? $ldap_user_base;
}
$smarty->assign("create_branch_selected", $preselect);
$smarty->assign("photo_max_mb", round(($photo_max_bytes ?? 2000000) / 1000000, 1));
$smarty->assign("show_undef", $display_show_undefined);

?>
