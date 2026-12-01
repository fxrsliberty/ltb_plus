<?php
/*
 * High-water numbering -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function numbering_take($ldap, $counterdn, $attr, $min, $max, $base) {
    return \Ltb\Numbering::take($ldap, (string) $counterdn, $attr, (int) $min, (int) $max, $base);
}
?>
