<?php
/*
 * Settings page: change the on/off switches (members of $settings_group only; checked in index.php)
 */

$result = "";
$changes = array();
$catalogue = settings_catalogue();
require_once("../lib/identifier.inc.php");

# current effective value of each switch, and the value the configuration files give (without stored values)
$effective = array();
foreach ($catalogue as $k => $section) { $effective[$k] = (bool) ($$k ?? false); }
$stored = settings_read($settings_file);
$configured = $effective;
foreach ($stored as $k => $v) { unset($configured[$k]); }

# the operators group choice lists the directory's groups (label: name and where it is)
$group_choices = array();
if (array_key_exists('operators_group', settings_choices())) {
    require_once("../lib/contexts.inc.php");
    [$sldap, $sres] = $ldapInstance->connect();
    if ($sldap) {
        $gs = @ldap_search($sldap, $ldap_base, $ldap_group_filter, array("cn"));
        $ge = $gs ? ldap_get_entries($sldap, $gs) : array("count" => 0);
        for ($i = 0; $i < $ge["count"]; $i++) {
            $p = ldap_explode_dn($ge[$i]["dn"], 0); unset($p["count"]); array_shift($p);
            $group_choices[$ge[$i]["dn"]] = ($ge[$i]["cn"][0] ?? $ge[$i]["dn"]) . " (" . context_label(implode(",", $p), $ldap_base) . ")";
        }
        asort($group_choices, SORT_NATURAL | SORT_FLAG_CASE);
    }
}
$choice_values = function ($k, $c) use (&$group_choices) { return $c['values'] === null ? array_merge(array(""), array_keys($group_choices)) : $c['values']; };

if (empty($_SESSION["settings_token"])) { $_SESSION["settings_token"] = bin2hex(random_bytes(16)); }

if ($_SERVER["REQUEST_METHOD"] === "POST") {
    if (!hash_equals($_SESSION["settings_token"], (string) ($_POST["token"] ?? ""))) {
        $result = "settingsexpired";
    } else {
        $new = $stored;
        if (($_POST["action"] ?? "") === "reset") {
            foreach ($stored as $k => $v) { $changes[] = "$k reset"; }
            $new = array();
        } else {
            foreach (settings_choices() as $k => $c) {
                $want = (string) ($_POST["c"][$k] ?? ($c['values'] === null ? (string) ($$k ?? "") : ""));
                if (in_array($want, $choice_values($k, $c), true) and $want !== (string) ($$k ?? "")) {
                    # the new operators group gets the description "operators" when it has none
                    if ($k === "operators_group" and $want !== "" and isset($sldap) and $sldap) {
                        $d = @ldap_read($sldap, $want, "(objectClass=*)", array("description")); $de = $d ? ldap_get_entries($sldap, $d) : array("count" => 0);
                        if (($de[0]["description"]["count"] ?? 0) == 0) { @ldap_mod_replace($sldap, $want, array("description" => array("operators"))); }
                    }
                    $changes[] = "$k " . ($want === "" ? "(typed)" : $want); $new[$k] = $want;
                }
            }
            $old_roles = settings_read_roles($settings_file); $new_roles = $old_roles;
            foreach ($catalogue as $k => $section) {
                if (in_array($k, settings_options())) { continue; }        # options have no "who"
                $current = $old_roles[$k] ?? ($feature_roles[$k] ?? "all");
                $w = (string) ($_POST["r"][$k] ?? $current);             # not sent: unchanged (never opened by omission)
                if (in_array($w, array("admin", "all"), true) and $w !== $current) {
                    $changes[] = "$k for " . ($w === "admin" ? "admins only" : "everyone signed in"); $new_roles[$k] = $w;
                }
            }
            foreach ($catalogue as $k => $section) {
                $want = isset($_POST["s"][$k]);
                if ($want !== $effective[$k]) { $changes[] = "$k " . ($want ? "on" : "off"); $new[$k] = $want; }
            }
        }
        if (empty($changes)) {
            $result = "settingsunchanged";
        } elseif (settings_write($settings_file, $new, $new_roles ?? array())) {
            $result = "settingssaved";
        } else {
            $result = "settingsnotsaved";
            error_log("Settings: cannot write $settings_file");
        }
        if ($audit_log_file and !empty($changes)) {
            auditlog($audit_log_file, "settings", $audit_admin, "updatesettings", $result, implode(", ", $changes));
        }
        if ($result === "settingssaved") {
            header("Location: index.php?page=settings&settingsresult=settingssaved");
            exit;
        }
    }
}
if (isset($_GET["settingsresult"]) and $_GET["settingsresult"] === "settingssaved") { $result = "settingssaved"; }

# group by section, in catalogue order
$sections = array();
foreach ($catalogue as $k => $section) {
    $roles_now = $roles_now ?? array_merge($feature_roles ?? array(), settings_read_roles($settings_file));
    $sections[$section][] = array("key" => $k, "on" => $effective[$k], "stored" => array_key_exists($k, $stored), "who" => $roles_now[$k] ?? "all", "option" => in_array($k, settings_options()));
}
$choice_items = array();
foreach (settings_choices() as $k => $c) {
    $labels = array();
    if ($c['values'] === null) { $labels = array("" => $messages["operatorsnone"] ?? "(none)") + $group_choices; $c['values'] = array_keys($labels); }
    foreach ($c['values'] as $v) {
        if (isset($labels[$v])) { continue; }
        if ($k === "create_identifier_format") { $labels[$v] = $v === "" ? ($messages["identifiertyped"] ?? $v) : $v . " (" . (identifier_formats()[$v] ?? "") . ")"; }
        else { $labels[$v] = $messages["theme_" . $v] ?? ucfirst($v); }
    }
    $choice_items[$c['section']][] = array("key" => $k, "value" => (string) ($$k ?? ""), "values" => $c['values'], "labels" => $labels, "stored" => array_key_exists($k, $stored));
}
$smarty->assign("settings_choice_sections", $choice_items);
$smarty->assign("identifier_examples", identifier_formats());
$smarty->assign("settings_sections", $sections);
$smarty->assign("settings_links", plugin_settings_links());     # pages plugins add under Settings
$smarty->assign("settings_token", $_SESSION["settings_token"]);
$smarty->assign("settingsresult", $result);
$smarty->assign("settings_writable", is_writable(dirname($settings_file)));
$smarty->assign("page_title", "settings");
$result = "";
?>
