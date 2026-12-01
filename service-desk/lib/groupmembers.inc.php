<?php
/*
 * Group members by kind of group -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function group_member_attribute($ldap, $groupdn, $default = "member") { return \Ltb\GroupMembers::memberAttribute($ldap, $groupdn, $default); }
function group_requires_member($ldap, $groupdn) { return \Ltb\GroupMembers::requiresMember($ldap, $groupdn); }
function group_is_posix_with_members($ldap, $groupdn) { return \Ltb\GroupMembers::isPosixWithMembers($ldap, $groupdn); }
function group_classes($ldap, $groupdn) { return \Ltb\GroupMembers::classes($ldap, $groupdn); }
function group_member_value($ldap, $attr, $userdn, $id_attr) { return \Ltb\GroupMembers::memberValue($ldap, $attr, $userdn, $id_attr); }
function group_location($dn, $base) { return \Ltb\GroupMembers::location($dn, $base); }
?>
