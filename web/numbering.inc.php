<?php
/*
 * High-water numbering: numbers are never given out twice (NIST SP 800-53 IA-4; as Active Directory and
 * 389-DS/FreeIPA DNA do). A counter entry holds the last number given out in a block; taking one is a
 * single LDAP modify "delete <last>, add <last+1>" that fails if someone else moved the counter first,
 * and is then retried. Without a counter entry: highest in use in the block + 1 (the old way).
 */
function numbering_take($ldap, $counterdn, $attr, $min, $max, $base) {
    for ($try = 0; $try < 20; $try++) {
        $last = null;
        if ($counterdn) {
            $s = @ldap_read($ldap, $counterdn, "(objectClass=*)", array($attr));
            $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
            if ($e["count"] == 1 and isset($e[0][strtolower($attr)][0])) { $last = intval($e[0][strtolower($attr)][0]); }
        }
        # never below what is in use (a counter left behind by a restore cannot hand out a taken number)
        $high = $min - 1;
        $q = @ldap_search($ldap, $base, "(" . $attr . "=*)", array($attr));
        $qe = $q ? ldap_get_entries($ldap, $q) : array("count" => 0);
        for ($i = 0; $i < $qe["count"]; $i++) { $v = intval($qe[$i][strtolower($attr)][0] ?? 0); if ($v >= $min and $v <= $max and $v > $high) { $high = $v; } }
        $next = max($high, $last ?? ($min - 1)) + 1;
        if ($next > $max) { return ""; }
        if ($last === null) { return strval($next); }                     # no counter: old behaviour
        $ok = @ldap_modify_batch($ldap, $counterdn, array(
            array("attrib" => $attr, "modtype" => LDAP_MODIFY_BATCH_REMOVE, "values" => array(strval($last))),
            array("attrib" => $attr, "modtype" => LDAP_MODIFY_BATCH_ADD, "values" => array(strval($next)))));
        if ($ok) { return strval($next); }
        usleep(100000 + random_int(0, 200000));                            # someone else took one: retry
    }
    return "";
}
?>
