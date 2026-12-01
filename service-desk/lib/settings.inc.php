<?php
/*
 * Settings page: the on/off switches an administrator may change from the web.
 *
 * Values are stored as JSON (true/false per known switch, nothing else) in $settings_file and applied
 * after the configuration files, so the page never writes PHP. Unknown names and non-boolean values in
 * the file are ignored.
 */

# switch => section; the default is whatever the configuration files set before the stored values apply
function settings_catalogue() {
    return array(
        'use_create' => 'accounts', 'use_update' => 'accounts', 'use_rename' => 'accounts',
        'use_delete' => 'accounts', 'use_enableaccount' => 'accounts', 'use_disableaccount' => 'accounts',
        'use_lockaccount' => 'accounts', 'use_unlockaccount' => 'accounts',
        'use_updatestarttime' => 'accounts', 'use_updateendtime' => 'accounts',  'use_createcontext' => 'accounts',
        'use_resetpassword' => 'passwords', 'use_resetpassword_resetchoice' => 'passwords',
        'use_checkpassword' => 'passwords', 'use_checkpasswordhistory' => 'passwords',
        'use_pwnedpasswords' => 'passwords',
        'use_searchall' => 'dashboards', 'use_searchlocked' => 'dashboards', 'use_searchdisabled' => 'dashboards',
        'use_searchexpired' => 'dashboards', 'use_searchwillexpire' => 'dashboards',
        'use_searchidle' => 'dashboards', 'use_searchinvalid' => 'dashboards',
        'use_lockcomment' => 'comments', 'use_lockcomment_required' => 'comments',
        'use_unlockcomment' => 'comments', 'use_unlockcomment_required' => 'comments',
        'use_enablecomment' => 'comments', 'use_enablecomment_required' => 'comments',
        'use_disablecomment' => 'comments', 'use_disablecomment_required' => 'comments',
        'use_groupmembership' => 'groups', 'use_groupmanagement' => 'groups',
        'use_creategroup' => 'groups', 'use_deletegroup' => 'groups',
        'use_directorytree' => 'dashboards',
        'use_showauditlog' => 'audit',
    ) + (function_exists('plugin_switches') ? plugin_switches() : array());     # switches plugins add
}

# options: switches that change how a feature behaves -- no "who may use it" (they follow the feature)
function settings_options() {
    return array('use_resetpassword_resetchoice', 'use_checkpasswordhistory', 'use_pwnedpasswords',
                 'use_lockcomment', 'use_lockcomment_required', 'use_unlockcomment', 'use_unlockcomment_required',
                 'use_enablecomment', 'use_enablecomment_required', 'use_disablecomment', 'use_disablecomment_required');
}

# features that are always for administrators only (not offered as a choice)
function settings_admin_only() { return array('use_settings', 'use_directorytree_edit'); }

# who may use each feature: "admin" (administrators only) or "all" (everyone who may sign in)
function settings_read_roles($file) {
    $out = array();
    if (!$file or !is_readable($file)) { return $out; }
    $data = json_decode((string) @file_get_contents($file), true);
    $known = settings_catalogue();
    foreach (($data["_roles"] ?? array()) as $k => $v) { if (isset($known[$k]) and !in_array($k, settings_options()) and in_array($v, array("admin", "all"), true)) { $out[$k] = $v; } }
    return $out;
}

# choice settings: name => section, allowed values (value => label key)
function settings_choices() {
    global $themes;
    require_once(__DIR__ . "/identifier.inc.php");
    $c = array('create_identifier_format' => array('section' => 'accounts', 'values' => array_keys(identifier_formats())));
    # color theme of every page, when the installer put several themes in place ($themes)
    if (is_array($themes ?? null) and count($themes) > 1) { $c['theme'] = array('section' => 'dashboards', 'values' => array_values($themes)); }
    # the operators group (one group, or none): its values are the directory's groups, listed by the
    # Settings page; stored values are checked to look like a DN here and against the list when saved
    global $operators_group;
    if (isset($operators_group)) { $c['operators_group'] = array('section' => 'accounts', 'values' => null); }
    return $c;
}

# a choice value: one of its listed values, or for an open choice (values null: a group) "" or a DN
function settings_choice_ok($choice, $v) {
    if ($choice['values'] === null) { return $v === "" or preg_match('/^[A-Za-z][\w-]*=[^,]+(,[A-Za-z][\w-]*=[^,]+)*$/', $v) === 1; }
    return in_array($v, $choice['values'], true);
}

# stored values: known switches with boolean values, known choices with an allowed value
function settings_read($file) {
    $out = array();
    if (!$file or !is_readable($file)) { return $out; }
    $data = json_decode((string) @file_get_contents($file), true);
    if (!is_array($data)) { return $out; }
    $known = settings_catalogue();
    $choices = settings_choices();
    foreach ($data as $k => $v) {
        if (isset($known[$k]) and is_bool($v)) { $out[$k] = $v; }
        if (isset($choices[$k]) and is_string($v) and settings_choice_ok($choices[$k], $v)) { $out[$k] = $v; }
    }
    return $out;
}

# write atomically (temporary file + rename); returns true on success
function settings_write($file, $values, $roles = null) {
    $known = settings_catalogue();
    $clean = array();
    $choices = settings_choices();
    foreach ($values as $k => $v) {
        if (isset($known[$k]) and is_bool($v)) { $clean[$k] = $v; }
        if (isset($choices[$k]) and is_string($v) and settings_choice_ok($choices[$k], $v)) { $clean[$k] = $v; }
    }
    ksort($clean);
    if ($roles === null) { $roles = settings_read_roles($file); }
    $r = array(); foreach ($roles as $k => $v) { if (isset($known[$k]) and in_array($v, array("admin", "all"), true)) { $r[$k] = $v; } }
    if ($r) { ksort($r); $clean["_roles"] = $r; }
    $tmp = $file . ".tmp" . getmypid();
    if (@file_put_contents($tmp, json_encode((object) $clean, JSON_PRETTY_PRINT) . "\n", LOCK_EX) === false) { return false; }
    @chmod($tmp, 0640);
    return @rename($tmp, $file);
}

# is the signed-in operator allowed to change settings (member of $settings_group)?
function settings_allowed($ldapInstance, $userdn, $group, $member_attr) {
    if (!$group or !$userdn) { return false; }
    $c = $ldapInstance->connect();
    if (!$c[0]) { return false; }
    $s = @ldap_read($c[0], $group, "(" . $member_attr . "=" . ldap_escape($userdn, "", LDAP_ESCAPE_FILTER) . ")", array("1.1"));
    return $s and ldap_count_entries($c[0], $s) == 1;
}
?>
