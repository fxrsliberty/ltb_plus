<?php

namespace Ltb;

/**
 * Contexts: the branches (organizational units) that already hold entries of a type, found from the
 * directory itself and labelled with their path from the root ("departments › engineering › groups").
 */
class Contexts
{
    /** a DN compared without case or spaces around commas */
    public static function normalize(string $dn): string
    {
        return strtolower(preg_replace('/\s*,\s*/', ',', trim($dn)));
    }

    public static function label(string $dn, string $base): string
    {
        $parts = ldap_explode_dn($dn, 1);
        if (!$parts) { return $dn; }
        unset($parts["count"]);
        $nb = count(ldap_explode_dn($base, 1)) - 1;
        $parts = array_slice($parts, 0, max(0, count($parts) - $nb));
        return $parts ? implode(" › ", array_reverse($parts)) : $base;
    }

    /** DN => label of every branch below $base holding an entry matching $filter, plus $always, the
     *  organizational units marked businessCategory=$marker (e.g. a new, still empty top-level container
     *  "for people"), and the organizational units inside all of those (even while empty) */
    public static function find($ldap, string $base, string $filter, array $always = array(), string $marker = ""): array
    {
        $out = array();
        if ($marker !== "") {
            $m = @PhpLDAP::ldap_search($ldap, $base, "(&(objectClass=organizationalUnit)(businessCategory=" . ldap_escape($marker, "", LDAP_ESCAPE_FILTER) . "))", array("1.1"));
            $me = $m ? PhpLDAP::ldap_get_entries($ldap, $m) : array("count" => 0);
            for ($i = 0; $i < ($me["count"] ?? 0); $i++) { $out[$me[$i]["dn"]] = self::label($me[$i]["dn"], $base); }
        }
        $s = @PhpLDAP::ldap_search($ldap, $base, $filter, array("1.1"));
        if ($s) {
            $e = PhpLDAP::ldap_get_entries($ldap, $s);
            for ($i = 0; $i < ($e["count"] ?? 0); $i++) {
                $p = ldap_explode_dn($e[$i]["dn"], 0); unset($p["count"]); array_shift($p);
                $parent = implode(",", $p);
                if ($parent !== "") { $out[$parent] = self::label($parent, $base); }
            }
        }
        foreach ($always as $dn) { if ($dn) { $out[$dn] = self::label($dn, $base); } }
        foreach (array_keys($out) as $holder) {
            $s2 = @PhpLDAP::ldap_search($ldap, $holder, "(objectClass=organizationalUnit)", array("1.1"));
            if (!$s2) { continue; }
            $e2 = PhpLDAP::ldap_get_entries($ldap, $s2);
            for ($i = 0; $i < ($e2["count"] ?? 0); $i++) { $out[$e2[$i]["dn"]] = self::label($e2[$i]["dn"], $base); }
        }
        asort($out, SORT_NATURAL | SORT_FLAG_CASE);
        return $out;
    }

    /** the offered context matching $dn (case and spaces ignored), or null */
    public static function allowed(string $dn, array $contexts): ?string
    {
        $k = self::normalize($dn);
        foreach ($contexts as $c => $label) { if (self::normalize($c) === $k) { return $c; } }
        return null;
    }
}
