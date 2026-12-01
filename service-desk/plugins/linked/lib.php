<?php
/*
 * Linked accounts (plugin): every active member of a source group gets a twin account <login><suffix>
 * (e.g. admins -> jane.doe.adm), kept in a mirror group, with its own password. A zone:
 *
 *   {"name": "adm", "label": "ADM", "source": <source group DN>, "suffix": ".adm",
 *    "branch": <DN where the twins live>, "group": <mirror group DN>, "uid_offset": 10000}
 *
 * Zones are added and removed on Settings > Linked accounts (administrators) and kept in one JSON file,
 * $linked_zones_file (next to the Settings file; the web server writes it, the nightly sync reads it). The
 * default place is next to the source group: twins in ou=<group> beside cn=<group>, the mirror group
 * cn=<group><suffix> in that same container.
 *
 * Active member = in the source group and not in the disabled-accounts group. A twin whose person is no
 * longer active is locked for good (the "leaver lock") and taken out of the mirror group; it is opened
 * again when the person is active again. Removing a zone closes its twins the same way (nothing is
 * deleted). Twins follow their person's names. The mirror group keeps memberUid in step when it is also
 * a Linux group. Used by Service Desk (account page, sync on group changes, Disable/Enable) and by
 * ltb-toolbox-linked (nightly sync, scripted zone lists, first administrator).
 */

const LINKED_LEAVER = "000001010000Z";

/** a problem for the administrators: the system log (tag ltb-toolbox-linked) and the web server's error log */
function linked_log($msg) {
    if (function_exists('openlog')) { openlog("ltb-toolbox-linked", LOG_PID, LOG_AUTHPRIV); syslog(LOG_WARNING, $msg); closelog(); }
    if (PHP_SAPI !== "cli") { error_log("Linked accounts: $msg"); }
}     # the permanent lock value, as Disable uses it

function linked_zones_file() {
    global $linked_zones_file, $settings_file;
    return (string) ($linked_zones_file ?? (dirname($settings_file ?? "/var/lib/service-desk/settings.json") . "/linked-zones.json"));
}

/** the stored zones as a list (as written; not checked) */
function linked_zones_list() {
    $f = linked_zones_file();
    $z = is_readable($f) ? json_decode((string) @file_get_contents($f), true) : array();
    return is_array($z) ? array_values(array_filter($z, 'is_array')) : array();
}

/** usable zones, name => zone (a removed zone stays in the list, marked "removed": its accounts are closed
 *  but still in the directory, so its number offset stays taken and the nightly check still skips them) */
function linked_zones() {
    $out = array();
    foreach (linked_zones_list() as $z) {
        $name = (string) ($z['name'] ?? "");
        if (!empty($z['removed'])) { continue; }
        if ($name === "" or empty($z['source']) or empty($z['suffix']) or empty($z['branch'])) { continue; }
        unset($z['name']);
        $out[$name] = array_merge(array('label' => $name, 'group' => '', 'uid_offset' => 10000), $z);
    }
    return $out;
}

/** write the zone list atomically, readable by the web server and root; true on success */
function linked_zones_write($list) {
    $f = linked_zones_file(); $dir = dirname($f);
    $tmp = $f . ".tmp" . getmypid();
    if (@file_put_contents($tmp, json_encode(array_values($list), JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES) . "\n", LOCK_EX) === false) { return false; }
    @chmod($tmp, 0640);
    # written by root (ltb-toolbox-linked): hand it to the folder's owner, the web server
    if (function_exists('posix_geteuid') and posix_geteuid() === 0) { @chown($tmp, fileowner($dir)); @chgrp($tmp, filegroup($dir)); }
    return @rename($tmp, $f);
}

/** the default place for a zone of $source with $suffix: [branch, mirror group] next to the source group */
function linked_default_place($source, $suffix) {
    $rdn = ldap_explode_dn($source, 1); $full = ldap_explode_dn($source, 0);
    if (!$rdn or !$full or $rdn["count"] < 2) { return array("", ""); }
    $name = $rdn[0]; unset($full["count"]); array_shift($full); $parent = implode(",", $full);
    $branch = "ou=" . ldap_escape($name, "", LDAP_ESCAPE_DN) . "," . $parent;
    return array($branch, "cn=" . ldap_escape($name . $suffix, "", LDAP_ESCAPE_DN) . "," . $branch);
}

/** the branch of every zone, removed ones too (their closed accounts are still there) */
function linked_all_branches() {
    $out = array(); foreach (linked_zones_list() as $z) { if (!empty($z['branch'])) { $out[linked_norm($z['branch'])] = $z['branch']; } }
    return array_values($out);
}

/** the people number block [lo, hi] (Service Desk's $create_uidnumber_min/max), or null when not set.
 *  Twins get the person's number + the zone's offset, never a number from the people counter. */
function linked_people_block() {
    global $create_uidnumber_min, $create_uidnumber_max;
    $lo = intval($create_uidnumber_min ?? 0); $hi = intval($create_uidnumber_max ?? 0);
    return ($lo > 0 and $hi >= $lo) ? array($lo, $hi) : null;
}

/** the branches whose people's numbers count (the people branch; a site may list others in
 *  $linked_people_bases) */
function linked_people_bases() {
    global $linked_people_bases, $ldap_user_base, $ldap_base;
    $b = array_filter((array) ($linked_people_bases ?? array()));
    return $b ? array_values($b) : array_filter(array($ldap_user_base ?? ($ldap_base ?? "")));
}

/** [min, max] of the uidNumbers people actually hold in the people branches (zones' twins left out), or null */
function linked_people_numbers($ldap) {
    static $cache = array();
    if (!$ldap) { return null; }
    $zb = array_map('linked_norm', linked_all_branches());
    $lo = null; $hi = null;
    foreach (linked_people_bases() as $base) {
        if (array_key_exists($base, $cache)) { $r = $cache[$base]; }
        else {
            $r = array();
            $s = @ldap_search($ldap, $base, "(&(objectClass=posixAccount)(uidNumber=*))", array("uidNumber"));
            $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
            for ($i = 0; $i < $e["count"]; $i++) {
                $dn = linked_norm($e[$i]["dn"]); $in = false;
                foreach ($zb as $b) { if (substr($dn, -strlen("," . $b)) === "," . $b) { $in = true; break; } }
                if (!$in) { $r[] = intval($e[$i]["uidnumber"][0]); }
            }
            $cache[$base] = $r;
        }
        foreach ($r as $n) { $lo = $lo === null ? $n : min($lo, $n); $hi = $hi === null ? $n : max($hi, $n); }
    }
    return $lo === null ? null : array($lo, $hi);
}

/** the numbers twins are made from: the people's actual numbers and the people block together, or null */
function linked_source_range($ldap) {
    $b = linked_people_block(); $a = linked_people_numbers($ldap);
    if (!$b and !$a) { return null; }
    if (!$b) { return $a; } if (!$a) { return $b; }
    return array(min($a[0], $b[0]), max($a[1], $b[1]));
}

/** the service-account block [lo, hi] ($create_service_uidnumber_min/max), or null */
function linked_service_block() {
    global $create_service_uidnumber_min, $create_service_uidnumber_max;
    $lo = intval($create_service_uidnumber_min ?? 0); $hi = intval($create_service_uidnumber_max ?? 0);
    return ($lo > 0 and $hi >= $lo) ? array($lo, $hi) : null;
}

/** why $off cannot be a zone's offset (message key), or "" when it can. The twins' range = the source range
 *  (people's actual numbers and the people block) + offset; it must stay out of the people block, the numbers
 *  people actually hold, the service-account block and every other zone's twins (removed ones too). */
function linked_offset_problem($off, $others, $ldap = null) {
    if ($off <= 0) { return "linkedzoneoffset"; }
    foreach ($others as $o) { if (intval($o['uid_offset'] ?? 0) === $off) { return "linkedzoneoffset"; } }
    $r = linked_source_range($ldap);
    if (!$r) { return ""; }
    $tlo = $r[0] + $off; $thi = $r[1] + $off;
    $hit = function ($x) use ($tlo, $thi) { return $x and $tlo <= $x[1] and $thi >= $x[0]; };
    if ($hit(linked_people_block()) or $hit(linked_people_numbers($ldap))) { return "linkedzoneoffsetblock"; }
    if ($hit(linked_service_block())) { return "linkedzoneoffsetservice"; }
    foreach ($others as $o) {
        $oo = intval($o['uid_offset'] ?? 0);
        if ($oo > 0 and $hit(array($r[0] + $oo, $r[1] + $oo))) { return "linkedzoneoffsetoverlap"; }
    }
    return "";
}

/** the next free number offset: the smallest multiple of a round step (one tenth of the source range's size
 *  rounded up to a power of ten, at least 1000; 10000 without any numbers) that passes linked_offset_problem */
function linked_next_offset($zones = null, $ldap = null) {
    $zones = $zones ?? linked_zones_list();
    $r = linked_source_range($ldap);
    $step = $r ? max(1000, (int) pow(10, (int) ceil(log10($r[1] - $r[0] + 2)) - 1)) : 10000;
    for ($k = 1; $k <= 10000; $k++) { if (linked_offset_problem($k * $step, $zones, $ldap) === "") { return $k * $step; } }
    return 0;
}

/** problems with a new zone against the existing ones (message keys; empty when fine) */
function linked_zone_problems($ldap, $z, $zones) {
    $bad = array();
    $dn = '/^[A-Za-z][\w-]*=[^,]+(,[A-Za-z][\w-]*=[^,]+)*$/';
    if (!preg_match('/^[a-z0-9][a-z0-9-]{0,30}$/', (string) ($z['name'] ?? ""))) { $bad[] = "linkedzonename"; }
    elseif (isset($zones[$z['name']])) { $bad[] = "linkedzonenametaken"; }
    if (!preg_match('/^\.[a-z0-9][a-z0-9._-]{0,30}$/', (string) ($z['suffix'] ?? ""))) { $bad[] = "linkedzonesuffix"; }
    foreach (array('source', 'branch', 'group') as $k) { if (!preg_match($dn, (string) ($z[$k] ?? ""))) { $bad[] = "linkedzonedn"; break; } }
    if (!$bad) {
        if (!linked_read($ldap, $z['source'], array("1.1"))) { $bad[] = "linkedzonenosource"; }
        $gp = ldap_explode_dn($z['group'], 0); unset($gp["count"]); array_shift($gp);
        foreach ($zones as $o) {
            # two zones in one branch: their suffixes must not end the same way (a twin must belong to one zone)
            if (linked_norm($o['branch']) === linked_norm($z['branch']) and
                (substr($o['suffix'], -strlen($z['suffix'])) === $z['suffix'] or substr($z['suffix'], -strlen($o['suffix'])) === $o['suffix'])) { $bad[] = "linkedzonesuffixtaken"; }
            if (linked_norm($o['group']) === linked_norm($z['group'])) { $bad[] = "linkedzonegrouptaken"; }
        }
        $op = linked_offset_problem(intval($z['uid_offset']), $zones, $ldap); if ($op !== "") { $bad[] = $op; }
    }
    return array_values(array_unique($bad));
}

/** make the zone's place: the branch (and missing containers above it) and the mirror group. Returns what
 *  was made; an entry that cannot be made is a line starting with FAILED */
function linked_zone_prepare($ldap, $z) {
    global $create_group_objectclass, $ldap_group_placeholder_member, $numbering_base, $attributes_map,
           $create_group_gidnumber_min, $create_group_gidnumber_max, $create_group_gidnumber_base, $ldap_base;
    $done = array();
    # containers from the top down: every missing organizational unit on the way to the branch, and to the
    # mirror group's container
    $gp = $z['group'] !== "" ? ldap_explode_dn($z['group'], 0) : array("count" => 0); unset($gp["count"]); array_shift($gp);
    foreach (array_unique(array_filter(array($z['branch'], implode(",", $gp)))) as $target) {
    $parts = ldap_explode_dn($target, 0); unset($parts["count"]);
    for ($i = count($parts) - 1; $i >= 0; $i--) {
        $dn = implode(",", array_slice($parts, $i));
        $nb = linked_norm($ldap_base); $nd = linked_norm($dn);
        if ($nd === $nb or substr($nb, -strlen("," . $nd)) === "," . $nd) { continue; }     # the base and above it
        if (linked_read($ldap, $dn, array("1.1"))) { continue; }
        if (stripos($parts[$i], "ou=") !== 0) { $done[] = "FAILED: $dn is missing and is not a container"; return $done; }
        $ou = ldap_explode_dn($dn, 1)[0];
        $e = array("objectClass" => array("top", "organizationalUnit"), "ou" => array($ou), "description" => array("linked accounts (" . $z['label'] . ")"));
        if (@ldap_add($ldap, $dn, $e)) { $done[] = "created $dn"; } else { $done[] = "FAILED to create $dn: " . ldap_error($ldap); return $done; }
    }
    }
    if ($z['group'] !== "" and !linked_read($ldap, $z['group'], array("1.1"))) {
        $ocs = array_values(array_unique(array_merge((array) ($create_group_objectclass ?? array('top', 'groupOfNames')), array('posixGroup'))));
        $lo = array_map('strtolower', $ocs);
        $cn = ldap_explode_dn($z['group'], 1)[0];
        $e = array("objectClass" => $ocs, "cn" => array($cn), "description" => array("linked accounts (" . $z['label'] . ")"));
        $ph = (string) ($ldap_group_placeholder_member ?? "");
        if (in_array("groupofnames", $lo) or in_array("groupofuniquenames", $lo)) {
            if ($ph === "") { $done[] = "FAILED: the mirror group needs a member and no placeholder is configured"; return $done; }
            $e["member"] = array($ph);
        }
        require_once(__DIR__ . "/../../lib/numbering.inc.php");
        $gid_attr = $attributes_map['gidnumber']['attribute'] ?? 'gidNumber';
        $num = numbering_take($ldap, ($numbering_base ?? "") ? "cn=groups," . $numbering_base : "", $gid_attr,
                              intval($create_group_gidnumber_min ?? 2000000), intval($create_group_gidnumber_max ?? 2999999),
                              ($create_group_gidnumber_base ?? "") ?: $ldap_base);
        if ($num === "") { $done[] = "FAILED: no free group number"; return $done; }
        $e[$gid_attr] = array($num);
        if (@ldap_add($ldap, $z['group'], $e)) { $done[] = "created " . $z['group'] . " (gid $num)"; }
        else { $done[] = "FAILED to create " . $z['group'] . ": " . ldap_error($ldap); }
    }
    return $done;
}

/** a zone as given (page, answers file), normalized and checked: [problems (message keys), zone, existing twins].
 *  The zone keeps "rdn" when given (cn / uid), else gets the one its branch's twins or the people use. */
function linked_zone_check($ldap, $z) {
    $rdn = strtolower(trim((string) ($z['rdn'] ?? "")));
    $z = array('name' => (string) ($z['name'] ?? ""), 'label' => trim((string) ($z['label'] ?? "")) ?: strtoupper((string) ($z['name'] ?? "")),
               'source' => trim((string) ($z['source'] ?? "")), 'suffix' => (string) ($z['suffix'] ?? ""),
               'branch' => trim((string) ($z['branch'] ?? "")), 'group' => trim((string) ($z['group'] ?? "")),
               'uid_offset' => intval($z['uid_offset'] ?? 0));
    if ($rdn !== "" and !in_array($rdn, array("cn", "uid"), true)) { return array(array("linkedzonerdn"), $z, array()); }
    # a removed zone added again keeps its offset (its accounts keep their numbers); else the next free one
    if ($z['uid_offset'] === 0) {
        foreach (linked_zones_list() as $o) { if (($o['name'] ?? "") === $z['name'] and !empty($o['removed'])) { $z['uid_offset'] = intval($o['uid_offset'] ?? 0); } }
        if ($z['uid_offset'] === 0) { $z['uid_offset'] = linked_next_offset(null, $ldap); }
    }
    if ($z['branch'] === "" or $z['group'] === "") {
        [$b, $g] = linked_default_place($z['source'], $z['suffix']);
        if ($z['branch'] === "") { $z['branch'] = $b; }
        if ($z['group'] === "") { $z['group'] = $g; }
    }
    $others = array();
    foreach (linked_zones_list() as $o) { if (($o['name'] ?? "") !== $z['name'] or empty($o['removed'])) { $others[(string) ($o['name'] ?? "")] = $o + array('uid_offset' => 0, 'suffix' => '', 'branch' => '', 'group' => ''); } }
    foreach ($others as $n => $o) { if (!empty($o['removed'])) { $others["~" . $n] = $o; unset($others[$n]); } }      # a removed name may be used again
    $bad = linked_zone_problems($ldap, $z, $others);
    if ($bad) { return array($bad, $z, array()); }
    $existing = linked_read($ldap, $z['branch'], array("1.1")) ? linked_branch_twins($ldap, $z) : array();
    if ($rdn !== "") { $z['rdn'] = $rdn; }
    else { $act = linked_active_sources($ldap, $z); $z['rdn'] = linked_rdn_attr($z, $existing, $act ? reset($act) : ""); }
    return array(array(), $z, $existing);
}

/** what adding a checked zone would do, nothing written: [lines, counts]. Counts: existing (accounts of the zone
 *  already in its branch), create, notcreate, lock, reopen, names, add (to the mirror group). A WARNING line
 *  leads when existing accounts would be locked (and says when it is more than half of them). */
function linked_zone_dryrun($ldap, $z, $existing) {
    $lines = linked_sync($ldap, $z, true);
    if ($z['group'] !== "" and !linked_read($ldap, $z['group'], array("1.1"))) { $lines[] = "would: create the group " . $z['group']; }
    $c = array('existing' => count($existing), 'create' => 0, 'notcreate' => 0, 'lock' => 0, 'reopen' => 0, 'names' => 0, 'add' => 0);
    foreach ($lines as $l) {
        foreach (array('create' => "would: create uid=", 'notcreate' => "would: NOT create", 'lock' => "would: lock ", 'reopen' => "would: reopen ", 'names' => "would: set names", 'add' => "would: add ") as $k => $pfx) {
            if (strpos($l, $pfx) === 0 or ($k === 'create' and strpos($l, "would: create cn=") === 0)) { $c[$k]++; }
        }
    }
    if ($c['lock'] > 0) {
        array_unshift($lines, "WARNING: adopting would LOCK " . $c['lock'] . " of the " . $c['existing'] . " existing account(s) in " . $z['branch']
            . ($c['lock'] * 2 > $c['existing'] ? " -- MORE THAN HALF: is the source group right?" : ""));
    }
    return array($lines, $c);
}

/** add a zone: check, make its place, store it, bring it in step. Returns [message key, lines]. When the
 *  branch already holds accounts of this zone (an adoption, e.g. twins made by an earlier tool), nothing is
 *  changed unless $adopt: the result is "linkedzoneadopt" with what the zone would do to them. With $guard (a
 *  scripted adoption), an adoption that would lock more than half of the existing accounts is refused unless
 *  the zone says lock_ok. */
function linked_zone_add($ldap, $z, $adopt = false, $guard = false) {
    $lock_ok = !empty($z['lock_ok']);
    [$bad, $z, $existing] = linked_zone_check($ldap, $z);
    if ($bad) { return array($bad[0], $bad); }
    if ($existing) {
        [$dry, $c] = linked_zone_dryrun($ldap, $z, $existing);
        if (!$adopt) {
            return array("linkedzoneadopt", array_merge(array(count($existing) . " account(s) of this zone already in " . $z['branch'] . " -- nothing changed; adopting them would:"),
                                                        $dry ?: array("nothing (they are in step)")));
        }
        if ($guard and $c['lock'] * 2 > $c['existing'] and !$lock_ok) {
            return array("linkedzonelockmany", array_merge($dry, array("refused: adopting zone " . $z['name'] . " would lock " . $c['lock'] . " of " . $c['existing']
                . " existing accounts -- check the source group, or add lock_ok: true to the zone")));
        }
    }
    $lines = linked_zone_prepare($ldap, $z);
    foreach ($lines as $l) { if (strpos($l, "FAILED") === 0) { return array("linkedzonefailed", $lines); } }
    # adding a removed zone again replaces its record (its accounts open again with the sync)
    $list = array_values(array_filter(linked_zones_list(), function ($o) use ($z) { return ($o['name'] ?? "") !== $z['name']; })); $list[] = $z;
    $before = linked_zones_list();
    if (!linked_zones_write($list)) { return array("linkedzonenotsaved", $lines); }
    $name = $z['name']; unset($z['name']);
    $z = array_merge(array('label' => $name, 'group' => '', 'uid_offset' => 10000), $z);
    $wfail = false;
    foreach (linked_sync($ldap, $z) as $l) { $lines[] = $l; if (strpos($l, "FAILED to") === 0) { $wfail = true; } }
    if ($wfail) {
        # a write was refused: the zone is not recorded (what was written before stays, listed above)
        linked_zones_write($before);
        $lines[] = "the zone was not recorded: a change in the directory was refused (see above)";
        linked_log("zone $name not recorded: a write was refused");
        return array("linkedzonefailed", $lines);
    }
    return array("linkedzoneadded", $lines);
}

/** remove a zone: its twins are closed (leaver lock, out of the mirror group); nothing is deleted */
function linked_zone_remove($ldap, $name) {
    $zones = linked_zones();
    if (!isset($zones[$name])) { return array("linkednotfound", array()); }
    $lines = linked_close_all($ldap, $zones[$name]);
    foreach ($lines as $l) { if (strpos($l, "FAILED") === 0) { $lines[] = "the zone stays: closing its accounts was refused"; return array("linkedzonefailed", $lines); } }
    $list = linked_zones_list();
    foreach ($list as $i => $z) { if (($z['name'] ?? "") === $name and empty($z['removed'])) { $list[$i]['removed'] = date('Y-m-d'); } }
    if (!linked_zones_write($list)) { return array("linkedzonenotsaved", $lines); }
    return array("linkedzoneremoved", $lines);
}

/** every twin of a zone closed: leaver lock, out of the mirror group */
function linked_close_all($ldap, $zone) {
    $done = array();
    $mirror = $zone['group'];
    $posix = ($mirror !== "" && linked_group_is_posix($ldap, $mirror));
    $inmirror = $mirror !== "" ? linked_members($ldap, $mirror) : array();
    $s = @ldap_list($ldap, $zone['branch'], "(objectClass=inetOrgPerson)", array("uid", "pwdAccountLockedTime"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    for ($i = 0; $i < $e["count"]; $i++) {
        $tdn = $e[$i]["dn"]; $tuid = $e[$i]["uid"][0] ?? "";
        if (linked_source_uid($zone, $tuid) === "") { continue; }
        if (($e[$i]["pwdaccountlockedtime"][0] ?? "") !== LINKED_LEAVER) {
            if (@ldap_mod_replace($ldap, $tdn, array("pwdAccountLockedTime" => array(LINKED_LEAVER)))) { $done[] = "closed $tuid"; }
            else { $done[] = "FAILED to close $tuid: " . ldap_error($ldap); }
        }
        if ($mirror !== "" and isset($inmirror[linked_norm($tdn)])) {
            $del = array("member" => array($tdn)); if ($posix) { $del["memberUid"] = array($tuid); }
            if (@ldap_mod_del($ldap, $mirror, $del) or @ldap_mod_del($ldap, $mirror, array("member" => array($tdn)))) { $done[] = "$tuid taken out of the mirror group"; }
        }
    }
    return $done;
}

/** every zone brought in step; failures go to the web server's error log too */
function linked_sync_all($ldap, $mode = "full") {
    $all = array();
    foreach (linked_zones() as $name => $z) { foreach (linked_sync($ldap, $z, false, $mode) as $d) { $all[] = "$name: $d"; } }
    foreach ($all as $d) { if (strpos($d, "FAILED") !== false and strpos($d, "no linked account for") === false) { linked_log($d); } }
    return $all;
}

function linked_norm($dn) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $dn))); }

function linked_read($ldap, $dn, $attrs) {
    $s = @ldap_read($ldap, $dn, "(objectClass=*)", $attrs);
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    return $e["count"] == 1 ? $e[0] : null;
}

function linked_members($ldap, $groupdn) {
    $g = linked_read($ldap, $groupdn, array("member", "uniqueMember"));
    $out = array();
    foreach (array("member", "uniquemember") as $a) { foreach (($g[$a] ?? array()) as $k => $v) { if ($k !== "count") { $out[linked_norm($v)] = $v; } } }
    return $out;
}

/** person DNs that are active members of the zone's source group */
function linked_active_sources($ldap, $zone) {
    global $disabled_accounts_group;
    $disabled = !empty($disabled_accounts_group) ? linked_members($ldap, $disabled_accounts_group) : array();
    $out = array();
    foreach (linked_members($ldap, $zone['source']) as $k => $dn) {
        if (isset($disabled[$k])) { continue; }
        $p = linked_read($ldap, $dn, array("uid", "objectClass"));
        if ($p and isset($p["uid"][0]) and in_array("inetorgperson", array_map('strtolower', array_filter($p["objectclass"] ?? array(), 'is_string')))) { $out[$k] = $dn; }
    }
    return $out;
}

function linked_twin_uid($zone, $uid) { return $uid . $zone['suffix']; }
/** the zone's twins already in its branch, found by their uid ATTRIBUTE (never by a DN built here: a directory
 *  may name its people cn=<login> or uid=<login>): lower-case uid => entry */
function linked_branch_twins($ldap, $zone) {
    $out = array();
    $s = @ldap_list($ldap, $zone['branch'], "(&(objectClass=inetOrgPerson)(uid=*))",
                    array("uid", "cn", "sn", "givenName", "displayName", "pwdAccountLockedTime", "uidNumber", "gidNumber", "homeDirectory", "userPassword"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    for ($i = 0; $i < $e["count"]; $i++) {
        $u = $e[$i]["uid"][0] ?? "";
        if (linked_source_uid($zone, $u) !== "") { $out[strtolower($u)] = $e[$i]; }
    }
    return $out;
}

/** one twin of the zone by its uid (entry with "dn"), or null */
function linked_find_twin($ldap, $zone, $tuid) {
    $s = @ldap_list($ldap, $zone['branch'], "(&(objectClass=inetOrgPerson)(uid=" . ldap_escape($tuid, "", LDAP_ESCAPE_FILTER) . "))",
                    array("uid", "pwdAccountLockedTime", "pwdChangedTime", "userPassword"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    return $e["count"] == 1 ? $e[0] : null;
}

/** the attribute of a DN's first part (lower case): "cn" for cn=x,... */
function linked_rdn_attr_of($dn) { $p = ldap_explode_dn((string) $dn, 0); return $p ? strtolower(explode("=", $p[0], 2)[0]) : ""; }

/** the RDN attribute new twins get: the zone's "rdn"; else what the branch's existing twins use; else what the
 *  directory uses for people (a source member's DN); else uid */
function linked_rdn_attr($zone, $twins, $persondn = "") {
    if (!empty($zone['rdn']) and preg_match('/^(cn|uid)$/i', $zone['rdn'])) { return strtolower($zone['rdn']); }
    foreach ($twins as $tw) { $a = linked_rdn_attr_of($tw["dn"]); if ($a === "cn" or $a === "uid") { return $a; } }
    $a = linked_rdn_attr_of($persondn);
    return ($a === "cn" or $a === "uid") ? $a : "uid";
}

/** the person a twin belongs to: the source member whose uid + suffix is the twin's uid */
function linked_source_uid($zone, $twinuid) {
    $s = $zone['suffix'];
    return (strlen($twinuid) > strlen($s) and substr($twinuid, -strlen($s)) === $s) ? substr($twinuid, 0, -strlen($s)) : "";
}

function linked_group_is_posix($ldap, $groupdn) {
    $g = linked_read($ldap, $groupdn, array("objectClass"));
    return $g and in_array("posixgroup", array_map('strtolower', array_filter($g["objectclass"] ?? array(), 'is_string')));
}

/** bring one zone in step; returns a list of what changed (empty when already in step). With $dry nothing is
 *  written: the lines say what would change ("would ..."). Twins are found by their uid attribute in the branch;
 *  an existing twin's RDN attribute, uid, uidNumber, gidNumber and home are never changed; when the RDN is cn,
 *  cn stays the login and only sn / givenName (and displayName when the twin has one) follow the person. */
function linked_sync($ldap, $zone, $dry = false, $mode = "full") {
    $done = array(); $w = $dry ? "would: " : "";
    $mirror = $zone['group'];
    $posix = ($mirror !== "" && linked_group_is_posix($ldap, $mirror));
    $mg = $mirror !== "" ? linked_read($ldap, $mirror, array("gidNumber")) : null;
    $mgid = $mg["gidnumber"][0] ?? "";
    $inmirror = $mirror !== "" ? linked_members($ldap, $mirror) : array();
    $twins = linked_branch_twins($ldap, $zone);
    $active = linked_active_sources($ldap, $zone);
    $rdn = linked_rdn_attr($zone, $twins, $active ? reset($active) : "");
    $want = array();
    foreach ($active as $k => $pdn) {
        $p = linked_read($ldap, $pdn, array("uid", "cn", "sn", "givenName", "displayName", "uidNumber"));
        if (!$p) { continue; }
        $uid = $p["uid"][0]; $tuid = linked_twin_uid($zone, $uid); $key = strtolower($tuid);
        $want[$key] = true;
        if ($mode === "close") { continue; }           # only closing: nothing made, renamed, reopened or added
        $display = ($p["displayname"][0] ?? ($p["cn"][0] ?? $uid)) . " (" . $zone['label'] . ")";
        $t = $twins[$key] ?? null;
        if (!$t) {
            $tdn = $rdn . "=" . ldap_escape($tuid, "", LDAP_ESCAPE_DN) . "," . $zone['branch'];
            $entry = array("objectClass" => array("top", "inetOrgPerson", "posixAccount", "shadowAccount"), "uid" => array($tuid),
                           "cn" => array($rdn === "cn" ? $tuid : $display), "sn" => array($p["sn"][0] ?? $uid),
                           "homeDirectory" => array("/home/" . $tuid), "loginShell" => array("/bin/bash"));
            if (isset($p["givenname"][0])) { $entry["givenName"] = array($p["givenname"][0]); }
            if (isset($p["uidnumber"][0])) { $entry["uidNumber"] = array((string) (intval($p["uidnumber"][0]) + intval($zone['uid_offset']))); }
            else { $entry["objectClass"] = array("top", "inetOrgPerson"); unset($entry["homeDirectory"], $entry["loginShell"]); }
            if (isset($entry["uidNumber"])) { $entry["gidNumber"] = array($mgid !== "" ? $mgid : (string) intval($entry["uidNumber"][0])); }
            # the twin's number must be free and outside the people block, else no twin until it is fixed
            if (isset($entry["uidNumber"])) {
                $n = intval($entry["uidNumber"][0]); $blk = linked_people_block(); $why = "";
                if ($blk and $n >= $blk[0] and $n <= $blk[1]) { $why = "uidNumber $n is inside the people block " . $blk[0] . "-" . $blk[1]; }
                else {
                    global $ldap_base;
                    $u = @ldap_search($ldap, $ldap_base, "(uidNumber=$n)", array("1.1")); $ue = $u ? ldap_get_entries($ldap, $u) : array("count" => 0);
                    if ($ue["count"] > 0) { $why = "uidNumber $n is taken by " . $ue[0]["dn"]; }
                }
                if ($why !== "") {
                    $msg = "FAILED: no linked account for $uid ($tuid): $why -- fix the number, then sync";
                    $done[] = $dry ? $w . "NOT create $tuid: $why" : $msg;
                    if (!$dry) { linked_log($msg); }
                    continue;
                }
            }
            $what = "$tdn" . (isset($entry["uidNumber"]) ? " (uidNumber " . $entry["uidNumber"][0] . ", gidNumber " . $entry["gidNumber"][0] . ")" : "");
            if ($dry) { $done[] = $w . "create $what"; }
            elseif (@ldap_add($ldap, $tdn, $entry)) { $done[] = "created $what"; }
            else { $done[] = "FAILED to create $tuid: " . ldap_error($ldap); continue; }
        } else {
            $tdn = $t["dn"]; $trdn = linked_rdn_attr_of($tdn);
            # names follow the person -- never the RDN attribute; cn only where cn is not the login (RDN uid)
            $names = array("sn" => $p["sn"][0] ?? $uid);
            if (isset($p["givenname"][0])) { $names["givenName"] = $p["givenname"][0]; }
            if ($trdn !== "cn") { $names["cn"] = $display; }
            if (isset($t["displayname"][0])) { $names["displayName"] = $display; }
            unset($names[$trdn]);
            $chg = array();
            foreach ($names as $a => $v) { if (($t[strtolower($a)][0] ?? null) !== $v) { $chg[$a] = array($v); } }
            if ($chg) {
                $desc = implode(", ", array_map(function ($a) use ($t, $chg) { return "$a " . ($t[strtolower($a)][0] ?? "-") . " -> " . $chg[$a][0]; }, array_keys($chg)));
                if ($dry) { $done[] = $w . "set names of $tuid: $desc"; }
                elseif (@ldap_mod_replace($ldap, $tdn, $chg)) { $done[] = "names of $tuid follow $uid: $desc"; }
                else { $done[] = "FAILED to set names of $tuid: " . ldap_error($ldap); }
            }
            if ($dry and isset($p["uidnumber"][0]) and isset($t["uidnumber"][0]) and intval($t["uidnumber"][0]) !== intval($p["uidnumber"][0]) + intval($zone['uid_offset'])) {
                $done[] = "note: $tuid keeps uidNumber " . $t["uidnumber"][0] . " (person + offset would be " . (intval($p["uidnumber"][0]) + intval($zone['uid_offset'])) . ")";
            }
            if (($t["pwdaccountlockedtime"][0] ?? "") === LINKED_LEAVER) {
                if ($dry) { $done[] = $w . "reopen $tuid (active again)"; }
                elseif (@ldap_mod_del($ldap, $tdn, array("pwdAccountLockedTime" => array()))) { $done[] = "reopened $tuid (active again)"; }
            }
        }
        if ($mirror !== "" and !isset($inmirror[linked_norm($tdn)])) {
            $add = array("member" => array($tdn)); if ($posix) { $add["memberUid"] = array($tuid); }
            if ($dry) { $done[] = $w . "add $tuid to the mirror group"; }
            elseif (@ldap_mod_add($ldap, $mirror, $add)) { $done[] = "$tuid added to the mirror group"; }
            elseif ($posix and @ldap_mod_add($ldap, $mirror, array("member" => array($tdn)))) { $done[] = "$tuid added to the mirror group (memberUid was there already)"; }
            else { $done[] = "FAILED to add $tuid to the mirror group: " . ldap_error($ldap); }
        }
    }
    # twins whose person is no longer active (keyed by uid): leaver lock, out of the mirror group
    foreach ($twins as $key => $tw) {
        if (isset($want[$key])) { continue; }
        $tdn = $tw["dn"]; $tuid = $tw["uid"][0];
        if (($tw["pwdaccountlockedtime"][0] ?? "") !== LINKED_LEAVER) {
            if ($dry) { $done[] = $w . "lock $tuid (person no longer active)"; }
            elseif (@ldap_mod_replace($ldap, $tdn, array("pwdAccountLockedTime" => array(LINKED_LEAVER)))) { $done[] = "locked $tuid (person no longer active)"; }
        }
        if ($mirror !== "" and isset($inmirror[linked_norm($tdn)])) {
            $del = array("member" => array($tdn)); if ($posix) { $del["memberUid"] = array($tuid); }
            if ($dry) { $done[] = $w . "take $tuid out of the mirror group"; }
            elseif (@ldap_mod_del($ldap, $mirror, $del) or @ldap_mod_del($ldap, $mirror, array("member" => array($tdn)))) { $done[] = "$tuid taken out of the mirror group"; }
        }
    }
    return $done;
}

/** zones whose source group is $groupdn (to sync after a membership change) */
function linked_zones_for_group($groupdn) {
    $out = array();
    foreach (linked_zones() as $n => $z) { if (linked_norm($z['source']) === linked_norm($groupdn)) { $out[$n] = $z; } }
    return $out;
}

/** the twins of a person, for the account page: name, uid, dn, state (none|open|failurelock|leaver) */
function linked_twins_of($ldap, $userdn) {
    $p = linked_read($ldap, $userdn, array("uid"));
    $uid = $p["uid"][0] ?? ""; $out = array();
    if ($uid === "") { return $out; }
    foreach (linked_zones() as $n => $z) {
        $t = linked_find_twin($ldap, $z, linked_twin_uid($z, $uid));
        if (!$t) { continue; }
        $tdn = $t["dn"];
        $lock = $t["pwdaccountlockedtime"][0] ?? "";
        $state = $lock === LINKED_LEAVER ? "leaver" : ($lock !== "" ? "failurelock" : "open");
        $out[] = array("zone" => $n, "label" => $z['label'], "uid" => linked_twin_uid($z, $uid), "dn" => $tdn, "state" => $state,
                       "haspassword" => (isset($t["pwdchangedtime"]) || isset($t["userpassword"])));      # INT: userPassword not readable
    }
    return $out;
}

/** the person a twin belongs to (DN), from the twin's uid: the person with uid = twin uid minus the suffix,
 *  outside the zones' branches; "" when not found or not unique */
function linked_person_of($ldap, $zone, $tuid) {
    global $ldap_base;
    $uid = linked_source_uid($zone, $tuid);
    if ($uid === "") { return ""; }
    $zb = array_map('linked_norm', linked_all_branches()); $out = array();
    $s = @ldap_search($ldap, $ldap_base, "(&(objectClass=inetOrgPerson)(uid=" . ldap_escape($uid, "", LDAP_ESCAPE_FILTER) . "))", array("1.1"));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    for ($i = 0; $i < $e["count"]; $i++) {
        $dn = linked_norm($e[$i]["dn"]); $in = false;
        foreach ($zb as $b) { if (substr($dn, -strlen("," . $b)) === "," . $b) { $in = true; } }
        if (!$in) { $out[] = $e[$i]["dn"]; }
    }
    return count($out) === 1 ? $out[0] : "";
}

/** a password strong enough for a linked account: 12+ characters, 3 of the 4 character kinds, not the login
 *  (the engine sets it as root, which the directory's own password policy does not check) */
function linked_password_ok($pw, $tuid) {
    if (strlen($pw) < 12) { return false; }
    $k = 0; foreach (array('/[a-z]/', '/[A-Z]/', '/[0-9]/', '/[^A-Za-z0-9]/') as $r) { $k += preg_match($r, $pw); }
    if ($k < 3) { return false; }
    foreach (preg_split('/[._-]/', strtolower($tuid)) as $part) { if (strlen($part) >= 3 and stripos($pw, $part) !== false) { return false; } }
    return true;
}

/** engine (root): set a twin's own password. The person proves who they are: a bind with their own main password
 *  ($main); only then, and only for their own twin, the new password is checked (not the main one, the
 *  directory's password rules) and set. Returns a message key. */
function linked_twin_setpw($ldap, $zone, $tuid, $main, $new) {
    global $ldap_url;
    $t = linked_find_twin($ldap, $zone, $tuid);
    if (!$t) { return "linkednotfound"; }
    if ($new === "" or $main === "") { return "linkedpasswordfailed"; }
    if (($t["pwdaccountlockedtime"][0] ?? "") === LINKED_LEAVER) { return "linkedleaver"; }
    $person = linked_person_of($ldap, $zone, $tuid);
    if ($person === "") { return "linkednotfound"; }
    $c = ldap_connect($ldap_url); ldap_set_option($c, LDAP_OPT_PROTOCOL_VERSION, 3);
    if (!@ldap_bind($c, $person, $main)) { linked_log("refused setpw for $tuid: wrong current password for $person"); return "linkedmainwrong"; }
    if ($new === $main) { return "linkedpasswordsame"; }
    if (!linked_password_ok($new, $tuid)) { return "linkedpasswordrefused"; }
    $why = function_exists('linked_policy_problem') ? linked_policy_problem($ldap, $t, $new) : "";
    if ($why !== "") { return "linkedpasswordrefused"; }
    if (@ldap_exop_passwd($ldap, $t["dn"], "", $new) === false) { linked_log("password for " . $t["dn"] . ": " . ldap_error($ldap)); return "linkedpasswordrefused"; }
    @ldap_mod_replace($ldap, $t["dn"], array("pwdFailureTime" => array()));
    return "linkedpasswordset";
}

/** engine (root): clear a twin's failed-password lock; a leaver lock is refused. Returns a message key. */
function linked_twin_unlock($ldap, $zone, $tuid) {
    $t = linked_find_twin($ldap, $zone, $tuid);
    if (!$t) { return "linkednotfound"; }
    $lock = $t["pwdaccountlockedtime"][0] ?? "";
    if ($lock === LINKED_LEAVER) { return "linkedleaver"; }
    if ($lock === "") { return "linkednotlocked"; }
    $ok = @ldap_mod_del($ldap, $t["dn"], array("pwdAccountLockedTime" => array()));
    @ldap_mod_replace($ldap, $t["dn"], array("pwdFailureTime" => array()));
    return $ok ? "linkedunlocked" : "linkedunlockfailed";
}

/** page side: run the engine through its sudo rule ($stdin goes to it, never the command line).
 *  Returns [result key, report lines, exit code]; "linkedengine" when it could not run. */
function linked_engine($args, $stdin = "") {
    $cmd = array_merge(array("sudo", "-n", "/usr/local/sbin/ltb-toolbox-linked"), $args);
    $p = @proc_open($cmd, array(0 => array("pipe", "r"), 1 => array("pipe", "w"), 2 => array("pipe", "w")), $pipes);
    if (!is_resource($p)) { return array("linkedengine", array("the linked accounts engine could not be started"), 127); }
    fwrite($pipes[0], $stdin); fclose($pipes[0]);
    $out = (string) stream_get_contents($pipes[1]); $err = (string) stream_get_contents($pipes[2]);
    $rc = proc_close($p);
    $lines = array_values(array_filter(explode("\n", $out), 'strlen')); $res = "";
    if ($lines and preg_match('/^result: ([a-z]+)$/', $lines[0], $m)) { $res = $m[1]; array_shift($lines); }
    if ($res === "") { $res = $rc === 0 ? "linkedzonesynced" : "linkedengine"; }
    if ($rc !== 0 and trim($err) !== "") { foreach (explode("\n", trim($err)) as $l) { $lines[] = $l; } }
    if ($res === "linkedengine") { linked_log("engine (" . implode(" ", $args) . ") failed, exit $rc: " . trim($err)); }
    return array($res, $lines, $rc);
}
?>
