<?php
/*
 * Delete a container (organizational unit). POST only, from the Directory Tree. Only an empty container,
 * never the directory base or a branch the configuration names (people, groups, numbering, departments).
 * Comes back to the Directory Tree, opened at the deleted container's place (its parent).
 */

$result = "";
$dn = trim($_POST["dn"] ?? "");

if ($_SERVER["REQUEST_METHOD"] !== "POST" or $dn === "") {
    $result = "dnrequired";
} else {
    [$ldap, $result] = $ldapInstance->connect();
    if ($ldap) {
        $result = "";
        $norm = function ($d) { return strtolower(preg_replace('/\s*,\s*/', ',', trim((string) $d))); };
        $under = $norm($dn) !== $norm($ldap_base) && substr($norm($dn), -strlen("," . $norm($ldap_base))) === "," . $norm($ldap_base);
        $s = $under ? @ldap_read($ldap, $dn, "(objectClass=organizationalUnit)", array("hasSubordinates")) : false;
        $e = $s ? ldap_get_entries($ldap, $s) : array("count" => 0);
        if ($e["count"] != 1) {
            $result = "noentriesfound";
        } else {
            foreach (array($ldap_user_base ?? "", $ldap_group_base ?? "", $numbering_base ?? "", $department_groups_base ?? "") as $p) {
                if ($p !== "" and $norm($p) === $norm($dn)) { $result = "contextprotected"; }
            }
            if ($result === "" and strtoupper($e[0]["hassubordinates"][0] ?? "FALSE") === "TRUE") { $result = "contextnotempty"; }
        }
        if ($result === "") {
            if (@ldap_delete($ldap, $dn)) {
                $result = "contextdeleteok";
            } else {
                error_log("LDAP - delete container failed for $dn: " . ldap_error($ldap));
                $result = "contextdeletefailed";
            }
            if ($audit_log_file) {
                auditlog($audit_log_file, $dn, $audit_admin, "deletecontext", $result, $_POST["comment"] ?? "");
            }
        }
    }
}
header('Location: index.php?page=directorytree&dn=' . urlencode($dn) . '&contextresult=' . urlencode($result));
exit;
?>
