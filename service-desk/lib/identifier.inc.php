<?php
/*
 * Identifier built from the names -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function identifier_formats() { return \Ltb\Identifier::formats(); }
function identifier_part($s) { return \Ltb\Identifier::part((string) $s); }
function identifier_build($format, $first, $last) { return \Ltb\Identifier::build((string) $format, (string) $first, (string) $last); }
function identifier_unique($ldap, $base, $attr, $id) { return \Ltb\Identifier::unique($ldap, $base, $attr, $id); }
?>
