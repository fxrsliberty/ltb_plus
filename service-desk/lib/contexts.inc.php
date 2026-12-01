<?php
/*
 * Contexts -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function context_label($dn, $base) { return \Ltb\Contexts::label($dn, $base); }
# $marker: organizational units marked businessCategory=<marker> count too ("people" / "groups": top-level
# containers made for that kind before they hold anything)
function contexts_for($ldap, $base, $filter, $always = array(), $marker = "") { return \Ltb\Contexts::find($ldap, $base, $filter, $always, $marker); }
function context_allowed($dn, $contexts) { return \Ltb\Contexts::allowed((string) $dn, $contexts); }
?>
