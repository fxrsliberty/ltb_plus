<?php

namespace Ltb;

/**
 * Linux (posix) logins for new accounts: next number (Numbering), primary group, home, shell.
 */
class Posix
{
    /** the gidNumber of a group ("" when missing) */
    public static function groupNumber($ldap, string $groupdn): string
    {
        $s = @PhpLDAP::ldap_read($ldap, $groupdn, "(objectClass=*)", array("gidNumber"));
        $e = $s ? PhpLDAP::ldap_get_entries($ldap, $s) : array("count" => 0);
        return $e[0]["gidnumber"][0] ?? "";
    }

    /**
     * Add posixAccount + shadowAccount attributes to a new entry (lowercase attribute keys, by reference).
     * $cfg: min, max, base (where numbers are looked for), counter (counter DN or ""), primary_group,
     * home (%uid% is replaced), shell. Returns "" or an error key: posixrangefull, posixnoprimarygroup.
     */
    public static function completeEntry($ldap, array &$entry, string $uid, array $cfg): string
    {
        $num = Numbering::take($ldap, $cfg["counter"] ?? "", "uidNumber", (int) $cfg["min"], (int) $cfg["max"], $cfg["base"]);
        if ($num === "") { return "posixrangefull"; }
        $gid = self::groupNumber($ldap, $cfg["primary_group"]);
        if ($gid === "") { return "posixnoprimarygroup"; }
        $have = array_map('strtolower', $entry["objectclass"] ?? array());
        foreach (array("posixAccount", "shadowAccount") as $oc) {
            if (!in_array(strtolower($oc), $have)) { $entry["objectclass"][] = $oc; }
        }
        $entry["uidnumber"] = array($num);
        $entry["gidnumber"] = array($gid);
        $entry["homedirectory"] = array(str_replace("%uid%", $uid, $cfg["home"]));
        $entry["loginshell"] = array($cfg["shell"]);
        return "";
    }
}
