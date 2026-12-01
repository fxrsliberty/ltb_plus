<?php

namespace Ltb;

/**
 * Numbers that are never given out twice (uidNumber, gidNumber, ...).
 *
 * High-water counter (NIST SP 800-53 IA-4; as Active Directory and 389-DS/FreeIPA DNA do): a counter
 * entry holds the last number given out in a block. Taking one is a single LDAP modify
 * "delete <last>, add <last+1>", which fails if someone else moved the counter first, and is retried.
 * The next number is never below the highest one in use in the block, so numbers set by other tools
 * (or a counter left behind by a restore) are respected. Without a counter: highest in use + 1.
 */
class Numbering
{
    /** highest value of $attr in [$min, $max] below $base, or $min - 1 */
    public static function highestInUse($ldap, string $base, string $attr, int $min, int $max): int
    {
        $high = $min - 1;
        $s = @PhpLDAP::ldap_search($ldap, $base, "(" . $attr . "=*)", array($attr));
        $e = $s ? PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
        for ($i = 0; $i < ($e["count"] ?? 0); $i++) {
            $v = intval($e[$i][strtolower($attr)][0] ?? 0);
            if ($v >= $min and $v <= $max and $v > $high) { $high = $v; }
        }
        return $high;
    }

    /** next free number in [$min, $max] (highest in use + 1), "" when the block is full */
    public static function nextFree($ldap, string $base, string $attr, int $min, int $max): string
    {
        $next = self::highestInUse($ldap, $base, $attr, $min, $max) + 1;
        return $next <= $max ? strval($next) : "";
    }

    /** take the next number through the counter entry $counterdn ("" = no counter); "" when full */
    public static function take($ldap, string $counterdn, string $attr, int $min, int $max, string $base, int $tries = 20): string
    {
        for ($try = 0; $try < $tries; $try++) {
            $last = null;
            if ($counterdn !== "") {
                $s = @PhpLDAP::ldap_read($ldap, $counterdn, "(objectClass=*)", array($attr));
                $e = $s ? PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
                if (($e["count"] ?? 0) == 1 and isset($e[0][strtolower($attr)][0])) { $last = intval($e[0][strtolower($attr)][0]); }
            }
            $next = max(self::highestInUse($ldap, $base, $attr, $min, $max), $last ?? ($min - 1)) + 1;
            if ($next > $max) { return ""; }
            if ($last === null) { return strval($next); }
            $ok = @PhpLDAP::ldap_modify_batch($ldap, $counterdn, array(
                array("attrib" => $attr, "modtype" => LDAP_MODIFY_BATCH_REMOVE, "values" => array(strval($last))),
                array("attrib" => $attr, "modtype" => LDAP_MODIFY_BATCH_ADD, "values" => array(strval($next)))));
            if ($ok) { return strval($next); }
            usleep(100000 + random_int(0, 200000));                // someone else took one: retry
        }
        return "";
    }
}
