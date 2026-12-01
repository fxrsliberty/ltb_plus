<?php
/*
 * Linux (posix) logins -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function posix_next_number($ldap, $base, $attr, $min, $max) { return \Ltb\Numbering::nextFree($ldap, $base, $attr, (int) $min, (int) $max); }
function posix_group_number($ldap, $groupdn) { return \Ltb\Posix::groupNumber($ldap, $groupdn); }
function posix_complete_entry($ldap, &$entry, $uid, $cfg) { return \Ltb\Posix::completeEntry($ldap, $entry, $uid, $cfg); }
?>
