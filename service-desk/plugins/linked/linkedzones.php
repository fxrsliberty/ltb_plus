<?php
/*
 * Settings > Linked accounts (administrators only; index.php checks): list the zones, add one, remove one,
 * bring all in step. POST with the form token; after a change the page comes back (post/redirect/get) with
 * the result and the details of what was made.
 */
require_once(__DIR__ . "/lib.php");
require_once(__DIR__ . "/../../lib/contexts.inc.php");
$page_template = "file:" . __DIR__ . "/templates/zones.tpl";
[$zl, $zr] = $ldapInstance->connect();

if ($_SERVER["REQUEST_METHOD"] === "POST") {
    # every change goes through the engine (root, its sudo rule): this page only checks the request and shows
    # the engine's report; the engine records a zone only when every change in the directory worked
    # the engine checks who is asking: this page passes the signed-in login and the password typed on the form
    # (used for this request only, never stored or logged) on the engine's stdin
    $res = ""; $lines = array(); $action = (string) ($_POST["action"] ?? "");
    $creds = (string) ($_SESSION["userlogin"] ?? "") . "\0" . (string) ($_POST["callerpw"] ?? "");
    if (empty($_SESSION["form_token"]) or !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
        $res = "settingsexpired";
    } elseif ($action === "add" and (string) ($_POST["source"] ?? "") === "") {
        $res = "linkedzonenosourcechosen";
    } elseif ($action === "add" and !in_array((string) ($_POST["place"] ?? ""), array("default", "other"), true)) {
        $res = "linkedzoneplace";
    } elseif ($action === "add" and ($_POST["place"] ?? "") === "default" and (trim((string) ($_POST["branch"] ?? "")) !== "" or trim((string) ($_POST["group"] ?? "")) !== "")) {
        $res = "linkedzoneplaceconflict";
    } elseif ($action === "add") {
        $other = ($_POST["place"] ?? "") === "other";
        $pending_zone = array(
            'name' => (string) ($_POST["name"] ?? ""), 'label' => (string) ($_POST["label"] ?? ""),
            'source' => (string) ($_POST["source"] ?? ""), 'suffix' => (string) ($_POST["suffix"] ?? ""),
            'branch' => $other ? (string) ($_POST["branch"] ?? "") : "", 'group' => $other ? (string) ($_POST["group"] ?? "") : "",
            'uid_offset' => intval($_POST["uid_offset"] ?? 0));
        [$res, $lines] = linked_engine(array("add"), $creds . "\0" . json_encode($pending_zone));
        if ($res === "linkedzoneadopt") { $_SESSION["linkedzones_pending"] = $pending_zone; }      # no password kept
        if ($audit_log_file) { auditlog($audit_log_file, $pending_zone["source"], $audit_admin, "linkedzoneadd", $res, $pending_zone["name"]); }
    } elseif ($action === "adopt" and !empty($_SESSION["linkedzones_pending"])) {
        # the administrator saw what adopting would do and confirmed it
        $pz = $_SESSION["linkedzones_pending"]; unset($_SESSION["linkedzones_pending"]);
        [$res, $lines] = linked_engine(array("add", "--adopt"), $creds . "\0" . json_encode($pz));
        if ($audit_log_file) { auditlog($audit_log_file, (string) ($pz["source"] ?? ""), $audit_admin, "linkedzoneadopt", $res, (string) ($pz["name"] ?? "")); }
    } elseif ($action === "remove") {
        $n = (string) ($_POST["name"] ?? "");
        [$res, $lines] = preg_match('/^[a-z0-9][a-z0-9-]{0,30}$/', $n) ? linked_engine(array("remove", $n), $creds) : array("linkednotfound", array());
        if ($audit_log_file) { auditlog($audit_log_file, "linked accounts", $audit_admin, "linkedzoneremove", $res, $n); }
    } elseif ($action === "sync") {
        [$res, $lines] = linked_engine(array("sync"), $creds);
    }
    $_SESSION["linkedzones_lines"] = array_slice($lines, 0, 200);
    header("Location: index.php?page=linkedzones&zoneresult=" . urlencode($res));
    exit;
}

# the zones, with how many accounts each has (open / closed)
$zones = array();
foreach (linked_zones() as $name => $z) {
    $open = 0; $closed = 0;
    if ($zl) {
        $s = @ldap_list($zl, $z['branch'], "(objectClass=inetOrgPerson)", array("uid", "pwdAccountLockedTime"));
        $e = $s ? ldap_get_entries($zl, $s) : array("count" => 0);
        for ($i = 0; $i < $e["count"]; $i++) {
            if (linked_source_uid($z, $e[$i]["uid"][0] ?? "") === "") { continue; }
            if (($e[$i]["pwdaccountlockedtime"][0] ?? "") === LINKED_LEAVER) { $closed++; } else { $open++; }
        }
    }
    $zones[] = array("name" => $name, "label" => $z['label'], "source" => $z['source'], "sourcelabel" => context_label($z['source'], $ldap_base),
                     "suffix" => $z['suffix'], "branch" => $z['branch'], "group" => $z['group'], "uid_offset" => $z['uid_offset'],
                     "open" => $open, "closed" => $closed);
}
# groups to pick a source from (label: name and where it is)
$groups = array();
if ($zl) {
    $gs = @ldap_search($zl, $ldap_base, $ldap_group_filter, array("cn"));
    $ge = $gs ? ldap_get_entries($zl, $gs) : array("count" => 0);
    for ($i = 0; $i < $ge["count"]; $i++) {
        $p = ldap_explode_dn($ge[$i]["dn"], 0); unset($p["count"]); array_shift($p);
        $groups[$ge[$i]["dn"]] = ($ge[$i]["cn"][0] ?? $ge[$i]["dn"]) . " (" . context_label(implode(",", $p), $ldap_base) . ")";
    }
    asort($groups, SORT_NATURAL | SORT_FLAG_CASE);
}
$zres = preg_replace('/[^a-z]/', '', (string) ($_GET["zoneresult"] ?? ""));
$smarty->assign("linked_zones", $zones);
$smarty->assign("linked_groups", $groups);
$smarty->assign("linked_next_offset", linked_next_offset(null, $zl));
$smarty->assign("zoneresult", $zres);
$smarty->assign("zonelines", $zres !== "" ? ($_SESSION["linkedzones_lines"] ?? array()) : array());
$smarty->assign("zonepending", ($zres === "linkedzoneadopt" and !empty($_SESSION["linkedzones_pending"])) ? $_SESSION["linkedzones_pending"]["name"] : "");
unset($_SESSION["linkedzones_lines"]);
$smarty->assign("page_title", "linkedzones");
?>
