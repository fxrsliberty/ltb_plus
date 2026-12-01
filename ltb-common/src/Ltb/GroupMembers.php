<?php

namespace Ltb;

/**
 * Group members by kind of group:
 *   groupOfNames, groupOfMembers -> member       (full DN)
 *   groupOfUniqueNames           -> uniqueMember (full DN)
 *   posixGroup only              -> memberUid    (the account's identifier, e.g. its uid)
 * A posixGroup that is also groupOfMembers/groupOfNames (rfc2307bis) keeps memberUid in step with member.
 */
class GroupMembers
{
    /** lowercase object classes of a group */
    public static function classes($ldap, string $groupdn): array
    {
        $s = @PhpLDAP::ldap_read($ldap, $groupdn, "(objectClass=*)", array("objectClass"));
        $e = $s ? PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
        return array_values(array_map('strtolower', array_filter($e[0]["objectclass"] ?? array(), 'is_string')));
    }

    /** the attribute holding members, from a list of object classes */
    public static function attributeFor(array $classes, string $default = "member"): string
    {
        $oc = array_map('strtolower', $classes);
        if (in_array("groupofnames", $oc) or in_array("groupofmembers", $oc)) { return "member"; }
        if (in_array("groupofuniquenames", $oc)) { return "uniqueMember"; }
        if (in_array("posixgroup", $oc)) { return "memberUid"; }
        return $default;
    }

    public static function memberAttribute($ldap, string $groupdn, string $default = "member"): string
    {
        return self::attributeFor(self::classes($ldap, $groupdn), $default);
    }

    /** groupOfNames / groupOfUniqueNames must keep a member; groupOfMembers and posixGroup need not */
    public static function requiresMember($ldap, string $groupdn): bool
    {
        $oc = self::classes($ldap, $groupdn);
        return in_array("groupofnames", $oc) or in_array("groupofuniquenames", $oc);
    }

    /** a Linux group that also lists members by DN: memberUid follows member */
    public static function isPosixWithMembers($ldap, string $groupdn): bool
    {
        $oc = self::classes($ldap, $groupdn);
        return in_array("posixgroup", $oc) and (in_array("groupofmembers", $oc) or in_array("groupofnames", $oc));
    }

    /** the value naming an account in such a group: its DN, or its identifier for memberUid */
    public static function memberValue($ldap, string $attr, string $userdn, string $idAttr): string
    {
        if (strcasecmp($attr, "memberUid") !== 0) { return $userdn; }
        $s = @PhpLDAP::ldap_read($ldap, $userdn, "(objectClass=*)", array($idAttr));
        $e = $s ? PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
        return $e[0][strtolower($idAttr)][0] ?? "";
    }

    /** "departments › engineering › groups": where an entry sits, from the root down (base left out) */
    public static function location(string $dn, string $base): string
    {
        $parts = ldap_explode_dn($dn, 1);
        if (!$parts) { return ""; }
        unset($parts["count"]);
        array_shift($parts);                                       // the entry itself
        $nb = count(ldap_explode_dn($base, 1)) - 1;
        $parts = array_slice($parts, 0, max(0, count($parts) - $nb));
        return implode(" › ", array_reverse($parts));
    }
}
