<?php
/*
 * Department groups -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function department_group_name($groupdn, $base) { return \Ltb\Departments::groupName((string) $groupdn, (string) $base); }
function department_sync($ldap, $persondn, $groupdn, $joined, $base, $attr = "departmentNumber") { \Ltb\Departments::sync($ldap, $persondn, $groupdn, (bool) $joined, (string) $base, $attr); }
?>
