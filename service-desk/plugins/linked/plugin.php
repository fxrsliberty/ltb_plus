<?php
/*
 * Linked accounts plugin (see README.md): registers its pages, its Settings switch and link, its card on the
 * account page and what it does after group changes, Disable and Enable. Included by index.php at the top
 * level, right after the configuration.
 */
require_once(__DIR__ . "/lib.php");

# configuration defaults (a site may set them in config.inc.local.php)
if (!isset($use_linkedunlock)) { $use_linkedunlock = true; }       # Unlock clears a twin's failed-password lock

plugin_lang(__DIR__ . "/lang");
plugin_switch('use_linkedunlock', 'accounts');
plugin_page('linkedaccount', __DIR__ . "/linkedaccount.php", false);     # own twin password / unlock (checked inside)
plugin_page('linkedzones', __DIR__ . "/linkedzones.php", true);          # Settings > Linked accounts
plugin_settings_link('linkedzones', 'index.php?page=linkedzones', 'fa-link');

# a change to a zone's source group brings that zone in step at once; Disable / Enable: every zone (twins follow
# their person: disabled -> closed, enabled -> opened again). The engine makes the changes (root, sudo rule).
plugin_on('group_changed', function ($ldap, $groupdn, $userdn, $added) {
    foreach (linked_zones_for_group($groupdn) as $n => $z) { linked_engine(array("sync", $n)); }
    return null;
});
plugin_on('account_disabled', function ($ldap, $dn) { if (linked_zones()) { linked_engine(array("sync")); } return null; });
plugin_on('account_enabled', function ($ldap, $dn) { if (linked_zones()) { linked_engine(array("sync")); } return null; });

# twins are made by the sync only: Create does not offer the zones' branches for new accounts
plugin_filter_on('people_branches', function ($branches) {
    $zb = array(); foreach (linked_zones() as $z) { $zb[linked_norm($z['branch'])] = true; }
    return array_filter($branches, function ($dn) use ($zb) { return !isset($zb[linked_norm($dn)]); }, ARRAY_FILTER_USE_KEY);
});

# account page: the person's twins (shown to the person, and to whoever may unlock them)
plugin_on('account_card', function ($dn) {
    global $ldapInstance, $smarty, $messages, $use_linkedunlock;
    if (!linked_zones()) { return null; }
    $self = strcasecmp(linked_norm($dn), linked_norm($_SESSION["userdn"] ?? "")) === 0;
    if (!$self and !($use_linkedunlock ?? false)) { return null; }
    [$l, $r] = $ldapInstance->connect();
    $twins = $l ? linked_twins_of($l, $dn) : array();
    if (!$twins) { return null; }
    foreach ($twins as $i => $tw) { $twins[$i]["statelabel"] = $messages["linkedstate_" . $tw["state"]] ?? $tw["state"]; }
    $smarty->assign("linked_twins", $twins);
    $smarty->assign("linked_self", $self);
    $smarty->assign("linked_dn", $dn);
    $smarty->assign("use_linkedunlock", $use_linkedunlock ?? false);
    $smarty->assign("linkedresult", preg_replace('/[^a-z]/', '', (string) ($_GET["linkedresult"] ?? "")));
    return $smarty->fetch("file:" . __DIR__ . "/templates/card.tpl");
});
?>
