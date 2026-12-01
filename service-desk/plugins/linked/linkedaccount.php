<?php
/*
 * Linked accounts plugin, from the account page. POST with the form token:
 *   action=setpassword  your OWN twin's password (twice; must differ from your main password)
 *   action=unlock       clear a failed-password lock on someone's twin ($use_linkedunlock); never a leaver lock
 * Comes back to the account page with the result.
 */
require_once(__DIR__ . "/lib.php");
$dn = (string) ($_POST["dn"] ?? "");
$zones = linked_zones(); $zone = $zones[(string) ($_POST["zone"] ?? "")] ?? null;
$action = (string) ($_POST["action"] ?? "");
$result = "";
if ($_SERVER["REQUEST_METHOD"] !== "POST" or $dn === "" or $zone === null) {
    $result = "linkednotfound";
} elseif (empty($_SESSION["form_token"]) or !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
    $result = "settingsexpired";
} else {
    # the twin of this person in this zone (read with Service Desk's account); the change itself is made by the
    # engine as root through its sudo rule -- the password goes on its standard input, never the command line
    [$ldap, $r] = $ldapInstance->connect();
    $p = $ldap ? linked_read($ldap, $dn, array("uid")) : null; $uid = $p["uid"][0] ?? "";
    $tuid = $uid !== "" ? linked_twin_uid($zone, $uid) : "";
    $zname = (string) ($_POST["zone"] ?? "");
    if (!$ldap) { $result = "ldaperror"; }
    elseif ($tuid === "") { $result = "linkednotfound"; }
    elseif ($action === "setpassword") {
        $p1 = (string) ($_POST["password"] ?? ""); $p2 = (string) ($_POST["password2"] ?? "");
        if (strcasecmp(linked_norm($dn), linked_norm($_SESSION["userdn"] ?? "")) !== 0) { $result = "linkedselfonly"; }
        elseif ($p1 === "" or $p1 !== $p2) { $result = "linkedpasswordmismatch"; }
        # the person's own current password proves it is them (checked by the engine with a bind), then the new one
        else { [$result, $lines] = linked_engine(array("setpw", $zname, $tuid), (string) ($_POST["mainpw"] ?? "") . "\0" . $p1); }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "linkedpassword", $result, $zone['label']); }
    } elseif ($action === "unlock") {
        $result = ($use_linkedunlock ?? false) ? linked_engine(array("unlock", $zname, $tuid), (string) ($_SESSION["userlogin"] ?? "") . "\0" . (string) ($_POST["callerpw"] ?? ""))[0] : "linkednotallowed";
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "linkedunlock", $result, $zone['label']); }
    } else { $result = "linkednotfound"; }
}
header("Location: index.php?page=display&dn=" . urlencode($dn) . "&linkedresult=" . urlencode($result));
exit;
?>
