<?php
/*
 * Plugins: optional parts of Service Desk kept in their own folder, plugins/<name>/plugin.php, so a site can
 * add or drop them without touching the application. index.php includes every plugin.php right after the
 * configuration (at the top level, so a plugin can set configuration defaults). A plugin registers what it
 * adds:
 *
 *   plugin_on($event, $callable)          run $callable on an event; events and their arguments:
 *       account_card($dn)                      -> HTML for a card on the account page (or null)
 *       account_disabled($ldap, $dn)           after Disable succeeded
 *       account_enabled($ldap, $dn)            after Enable succeeded
 *       group_changed($ldap, $groupdn, $userdn, $added)   after a membership change through Service Desk
 *   plugin_filter_on($name, $callable)    change a value: people_branches($branches) -> the branches Create
 *                                          offers for a new account (DN => label)
 *   plugin_page($name, $file, $admin_only) an extra page, index.php?page=$name ($file is included like a page;
 *                                          it may set $page_template to a template file of its own)
 *   plugin_switch($key, $section)         an on/off switch on the Settings page (section as in settings_catalogue)
 *   plugin_settings_link($label_key, $url, $icon)   a link in the Settings page's "More settings" card
 *   plugin_lang($dir)                     language files: $dir/en.inc.php, then $dir/<language>.inc.php
 *
 * A failing callback is logged and skipped; it never stops the page.
 */

$GLOBALS['plugin_registry'] = array('on' => array(), 'filter' => array(), 'pages' => array(), 'switches' => array(),
                                    'links' => array(), 'lang' => array());

/** the plugin.php files to include, in name order */
function plugin_files() {
    $f = glob(__DIR__ . "/../plugins/*/plugin.php") ?: array();
    sort($f);
    return $f;
}

function plugin_on($event, $callable) { $GLOBALS['plugin_registry']['on'][$event][] = $callable; }
function plugin_filter_on($name, $callable) { $GLOBALS['plugin_registry']['filter'][$name][] = $callable; }
function plugin_page($name, $file, $admin_only = true) {
    if (preg_match('/^[\w-]+$/', $name)) { $GLOBALS['plugin_registry']['pages'][$name] = array('file' => $file, 'admin_only' => (bool) $admin_only); }
}
function plugin_switch($key, $section) { $GLOBALS['plugin_registry']['switches'][$key] = $section; }
function plugin_settings_link($label_key, $url, $icon = 'fa-puzzle-piece') {
    $GLOBALS['plugin_registry']['links'][] = array('label' => $label_key, 'url' => $url, 'icon' => $icon);
}
function plugin_lang($dir) { $GLOBALS['plugin_registry']['lang'][] = $dir; }

/** run an event; returns the non-null results */
function plugin_call($event, ...$args) {
    $out = array();
    foreach ($GLOBALS['plugin_registry']['on'][$event] ?? array() as $cb) {
        try { $r = $cb(...$args); } catch (\Throwable $e) { error_log("Plugin event $event: " . $e->getMessage()); $r = null; }
        if ($r !== null) { $out[] = $r; }
    }
    return $out;
}

/** pass a value through every filter registered under $name */
function plugin_filter($name, $value, ...$args) {
    foreach ($GLOBALS['plugin_registry']['filter'][$name] ?? array() as $cb) {
        try { $value = $cb($value, ...$args); } catch (\Throwable $e) { error_log("Plugin filter $name: " . $e->getMessage()); }
    }
    return $value;
}

function plugin_pages() { return $GLOBALS['plugin_registry']['pages']; }
function plugin_switches() { return $GLOBALS['plugin_registry']['switches']; }
function plugin_settings_links() { return $GLOBALS['plugin_registry']['links']; }

/** add the plugins' messages (English first, then the page language) */
function plugin_load_lang(&$messages, $lang) {
    foreach ($GLOBALS['plugin_registry']['lang'] as $dir) {
        if (is_readable("$dir/en.inc.php")) { include("$dir/en.inc.php"); }
        if ($lang !== "en" and preg_match('/^[\w-]+$/', $lang) and is_readable("$dir/$lang.inc.php")) { include("$dir/$lang.inc.php"); }
    }
}
?>
