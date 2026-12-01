<?php
/*
 * Change or remove an account's photo ($use_updatephoto): POST from the account page, with the form token.
 */
$dn = $_POST["dn"] ?? "";
$result = "";
$attr = strtolower($photo_ldap_attribute ?? "jpegPhoto");
require_once("../lib/photo.inc.php");

if ($_SERVER["REQUEST_METHOD"] !== "POST" or $dn === "") {
    $result = "dnrequired";
} elseif (empty($_SESSION["form_token"]) or !hash_equals($_SESSION["form_token"], (string) ($_POST["token"] ?? ""))) {
    $result = "settingsexpired";
} else {
    [$ldap, $connect_result] = $ldapInstance->connect();
    if (!$ldap) {
        $result = "ldaperror";
    } elseif (!account_dn_ok($ldapInstance, $dn)) {
        $result = "noentriesfound";
    } elseif (($_POST["action"] ?? "") === "remove") {
        $s = @ldap_read($ldap, $dn, "(objectClass=*)", array($attr));
        $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
        if (!isset($e[0][$attr])) { $result = "photonone"; }
        else { $result = @ldap_mod_replace($ldap, $dn, array($attr => array())) ? "photoremoved" : "photonotsaved"; }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "removephoto", $result, ""); }
    } else {
        [$jpeg, $err] = photo_from_upload($_FILES["photo"] ?? null, $photo_max_bytes ?? 2000000, $photo_max_px ?? 480);
        if ($err) { $result = $err; }
        elseif ($jpeg === null) { $result = "photonofile"; }
        else { $result = @ldap_mod_replace($ldap, $dn, array($attr => array($jpeg))) ? "photosaved" : "photonotsaved"; }
        if ($audit_log_file) { auditlog($audit_log_file, $dn, $audit_admin, "updatephoto", $result, ""); }
    }
}
if ($result === "photonotsaved") { error_log("Photo update failed for $dn: " . (isset($ldap) && $ldap ? ldap_error($ldap) : "")); }
header("Location: index.php?page=display&dn=" . urlencode($dn) . "&photoresult=" . urlencode($result));
exit;
?>
