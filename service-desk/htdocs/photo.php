<?php
/*
 * Serve an account's photo (page=photo&dn=...): signed-in operators only, accounts of the user search only.
 */
$dn = $_GET["dn"] ?? "";
[$ldap, $connect_result] = $ldapInstance->connect();
$attr = $photo_ldap_attribute ?? "jpegPhoto";
if ($ldap and $dn !== "" and account_dn_ok($ldapInstance, $dn)) {
    $s = @ldap_read($ldap, $dn, "(objectClass=*)", array($attr));
    $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
    $bytes = $e[0][strtolower($attr)][0] ?? "";
    if ($bytes !== "") {
        header("Content-Type: image/jpeg");
        header("Cache-Control: private, max-age=300");
        header("X-Content-Type-Options: nosniff");
        echo $bytes;
        exit;
    }
}
http_response_code(404);
exit;
?>
