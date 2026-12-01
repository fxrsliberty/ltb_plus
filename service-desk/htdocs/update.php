<?php
/*
 * Update an entry
 */

$result = "";
$dn = "";
$entry = "";
$action = "displayform";
$result = "";

if (isset($_POST["dn"]) and $_POST["dn"]) {
    $dn = $_POST["dn"];
    $action = "updateentry";
} elseif (isset($_GET["dn"]) and $_GET["dn"]) {
    $dn = $_GET["dn"];
} elseif (isset($entry_dn)) {
    $dn = $entry_dn;
} else {
    $result = "dnrequired";
    $page = "error";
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

        # DN match
        if ( !account_dn_ok($ldapInstance, $dn) ) {
            $result = "noentriesfound";
            $page = "error";
            error_log("LDAP - $dn not found using the configured search settings, reject request");
        } else {

            # Update entry
            if ($action == "updateentry" and !empty($_SESSION["form_token"]) and !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
                $result = "settingsexpiredform";
                $action = "displayform";
            }
            if ($action == "updateentry") {

                # Get all data
                $update_attributes = array();
                $submitted_update_items = array();
                foreach ($update_items as $item) {
                    $values = array();
                    $item_keys = preg_grep("/^$item(\d+)$/", array_keys($_POST));
                   if (!empty($item_keys)) {
                       $submitted_update_items[] = $item;
                   }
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

                    $update_attributes[ $attributes_map[$item]['attribute'] ] = $values;
                }

                # Use macros
                foreach ($update_items_macros as $item => $macro) {
                   $submitted_update_items[] = $item;
                    $value = preg_replace_callback('/%(\w+)%/',
                        function ($matches) use ($item, $update_attributes, $attributes_map) {
                            return $update_attributes[ $attributes_map[$matches[1]]['attribute'] ][0];
                        },
                        $macro);
                    error_log( "Use macro $macro for item $item: $value" );
                    $update_attributes[ $attributes_map[$item]['attribute'] ] = [$value];
                }


                # Photo, part of the same form: a new one replaces it, the check box removes it
                $photo_result = "";
                if ($use_updatephoto ?? false) {
                    require_once("../lib/photo.inc.php");
                    $pattr = strtolower($photo_ldap_attribute ?? "jpegPhoto");
                    [$jpeg, $perr] = photo_from_upload($_FILES["photo"] ?? null, $photo_max_bytes ?? 2000000, $photo_max_px ?? 480);
                    if ($perr) { $photo_result = $perr; }
                    elseif ($jpeg !== null) { $update_attributes[$pattr] = array($jpeg); $photo_result = "photosaved"; }
                    elseif (!empty($_POST["photo_remove"])) { $update_attributes[$pattr] = array(); $photo_result = "photoremoved"; }
                }

                list($prehook_return, $prehook_message, , $update_attributes) =
                      hook($hook_config['updateAccount']['before'] ?? null, 'updateAccount', "", array("dn" => $dn, "entry" => $update_attributes));

                if ($photo_result !== "" and !in_array($photo_result, array("photosaved", "photoremoved"))) {
                    $result = $photo_result;                       # a refused photo: nothing is saved
                    $action = "displayform";
                } elseif ( $prehook_return > 0 and !$hook_config['updateAccount']['before']['ignoreError']) {
                    $result = "hookerror";
                    $action = "displayform";
                } else {
                   $missing_attributes = \Ltb\Attributes::findMissingMandatoryAttributes('update', $attributes_map, $update_attributes, array_unique($submitted_update_items));
                   if (!empty($missing_attributes)) {
                       error_log("Update rejected for missing mandatory attributes: " . implode(", ", $missing_attributes) . " on $dn");
                       $result = "mandatoryattributerequired";
                       $action = "displayform";
                    } else {
                       # Update entry
                       if (!ldap_mod_replace($ldap, $dn, $update_attributes)) {
                           error_log("LDAP - modify failed for $dn");
                            $result = "updatefailed";
                            $action = "displayform";
                        } else {
                           $errno = ldap_errno($ldap);
                           if ( $errno ) {
                               error_log("LDAP - modify error $errno (".ldap_error($ldap).") for $dn");
                               $result = "updatefailed";
                               $action = "displayform";
                           } else {
                               $result = "updateok";
                               $action = "displayentry";
                           }
                       }
                   }
                }

                if ( $result === "updateok" ) {
                    list($posthook_return, $posthook_message) =
                          hook($hook_config['updateAccount']['after'] ?? null, 'updateAccount', "", array("dn" => $dn, "entry" => $update_attributes));
                }

                if ($audit_log_file) {
                    auditlog($audit_log_file, $dn, $audit_admin, "updateentry", $result, $comment ?? "");
                    if ($result === "updateok" and in_array($photo_result ?? "", array("photosaved", "photoremoved"))) {
                        auditlog($audit_log_file, $dn, $audit_admin, $photo_result === "photosaved" ? "updatephoto" : "removephoto", $photo_result, "");
                    }
                }

            }
            # Display form
            if ($action == "displayform") {

                # Search attributes
                $attributes = array();
                $search_items = array_merge($display_items, $update_items);
                foreach( $search_items as $item ) {
                    $attributes[] = $attributes_map[$item]['attribute'];
                }
                $attributes[] = $attributes_map[$display_title]['attribute'];

                # Search entry
                $search = ldap_read($ldap, $dn, $ldap_user_filter, $attributes);
                $errno = ldap_errno($ldap);

                if ( $errno ) {
                    $result = "ldaperror";
                    error_log("LDAP - Search error $errno  (".ldap_error($ldap).")");
                } else {

                    $entries = ldap_get_entries($ldap, $search);
                    $entry = $ldapInstance->sortEntry($entries[0], $attributes_map);

                    # read-only parts of the form: where the entry sits, its Linux login, whether it has a photo
                    require_once("../lib/contexts.inc.php");
                    $pp = ldap_explode_dn($dn, 0); unset($pp["count"]); array_shift($pp);
                    $edit_location = context_label(implode(",", $pp), $ldap_base);
                    $px = @ldap_read($ldap, $dn, "(objectClass=*)", array("uidNumber", "gidNumber", "homeDirectory", "loginShell", strtolower($photo_ldap_attribute ?? "jpegPhoto")));
                    $pe = $px ? ldap_get_entries($ldap, $px) : array("count" => 0);
                    $edit_hasphoto = isset($pe[0][strtolower($photo_ldap_attribute ?? "jpegPhoto")]);
                    $edit_posix = null;
                    if (isset($pe[0]["uidnumber"][0])) {
                        $edit_posix = array("uidnumber" => $pe[0]["uidnumber"][0], "gidnumber" => $pe[0]["gidnumber"][0] ?? "",
                                            "homedirectory" => $pe[0]["homedirectory"][0] ?? "", "loginshell" => $pe[0]["loginshell"][0] ?? "", "groupname" => "");
                        if ($edit_posix["gidnumber"] !== "") {
                            $g = @ldap_search($ldap, $ldap_group_base ?? $ldap_base, "(&(objectClass=posixGroup)(gidNumber=" . ldap_escape($edit_posix["gidnumber"], "", LDAP_ESCAPE_FILTER) . "))", array("cn"));
                            $ge = $g ? ldap_get_entries($ldap, $g) : array("count" => 0);
                            $edit_posix["groupname"] = $ge[0]["cn"][0] ?? "";
                        }
                    }

                    # Compute lists
                    $item_list = array();

                    foreach ($update_items as $item) {
                        if ( $attributes_map[$item]["type"] === "static_list") {
                            $item_list[$item] = isset($attributes_static_list[$item]) ? $attributes_static_list[$item] : array();
                        }
                        if ( $attributes_map[$item]["type"] === "list") {
                            $item_list[$item] = $ldapInstance->get_list( $attributes_list[$item]["base"], $attributes_list[$item]["filter"], $attributes_list[$item]["key"], $attributes_list[$item]["value"]  );
                        }
                    }
                }
            }

        }}
}

if ( $action == "displayentry" ) {
    $location = 'index.php?page=display&dn='.urlencode($dn).'&updateresult='.$result;
    if ( isset($prehook_return) and
         isset($hook_config['updateAccount']['before']['displayError']) and
         $hook_config['updateAccount']['before']['displayError'] and
         $prehook_return > 0 ) {
        $location .= '&prehookupdateresult='.$prehook_message;
    }
    if ( isset($posthook_return) and
         isset($hook_config['updateAccount']['after']['displayError']) and
         $hook_config['updateAccount']['after']['displayError'] and
         $posthook_return > 0 ) {
        $location .= '&posthookupdateresult='.$posthook_message;
    }
    header('Location: '.$location);
}

$smarty->assign("entry", $entry);
$smarty->assign("dn", $dn);
$smarty->assign("action", $action);

$smarty->assign("item_list", $item_list ?? null);

$smarty->assign("card_title", $display_title);
$smarty->assign("card_items", array_unique(array_merge($display_items, $update_items)));
$smarty->assign("update_items", $update_items);
$smarty->assign("show_undef", $display_show_undefined);
# the same form as Create entry: identifier shown read-only first, then the editable fields
$smarty->assign("form_items_shown", array_values(array_unique(array_merge(isset($attributes_map['identifier']) ? array('identifier') : array(), $update_items))));
$smarty->assign("edit_location", $edit_location ?? "");
$smarty->assign("edit_posix", $edit_posix ?? null);
$smarty->assign("edit_hasphoto", $edit_hasphoto ?? false);
$smarty->assign("create_photo", $use_updatephoto ?? false);
$smarty->assign("create_types", false);
$smarty->assign("photo_max_mb", round(($photo_max_bytes ?? 2000000) / 1000000, 1));
$smarty->assign("updateresult", $result);

?>
