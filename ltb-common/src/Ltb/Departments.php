<?php

namespace Ltb;

/**
 * Department groups and the department attribute, kept in step: membership of a group below the
 * department base is the source of truth; the attribute (departmentNumber) on the person follows it,
 * one value per department group (the group's name).
 */
class Departments
{
    /** the department name of a group below $base ("" when the group is not a department group) */
    public static function groupName(string $groupdn, string $base): string
    {
        if ($base === "") { return ""; }
        $g = Contexts::normalize($groupdn); $b = Contexts::normalize($base);
        if (substr($g, -strlen(",$b")) !== ",$b") { return ""; }
        $rdn = ldap_explode_dn($groupdn, 1);
        return $rdn ? $rdn[0] : "";
    }

    /** a person joined (true) or left (false) a group: add or remove the department value */
    public static function sync($ldap, string $persondn, string $groupdn, bool $joined, string $base, string $attr = "departmentNumber"): void
    {
        $name = self::groupName($groupdn, $base);
        if ($name === "") { return; }
        if ($joined) { @PhpLDAP::ldap_mod_add($ldap, $persondn, array($attr => array($name))); }
        else { @PhpLDAP::ldap_mod_del($ldap, $persondn, array($attr => array($name))); }
    }
}
