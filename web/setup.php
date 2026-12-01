<?php
/*
 * LDAP ToolBox first-time setup: create the first administrator from the web, once, with the setup code
 * that ltb-toolbox-install.sh wrote to /etc/ltb-toolbox/setup-code (root only). Open only while the admin
 * group has no member, the code is unused and less than 24 hours old; 10 wrong codes lock it.
 *   GET  ?status   -> {"open": true|false}
 *   POST code, name, password, password2 -> redirect to the sign-in page, or back with an error
 */
header("Cache-Control: no-store");
$state_file = "/var/lib/ltb-toolbox/setup.json";
require "/etc/service-desk/config.inc.local.php";        # directory settings (readable by the web server)

function audit_line($what, $result) {
    $l = json_encode(array("date" => date("D, d M Y H:i:s"), "ip" => $_SERVER["REMOTE_ADDR"] ?? "", "user_dn" => "setup",
                           "done_by" => "first-time setup", "action" => $what, "result" => $result));
    @file_put_contents("/var/log/service-desk/audit.log", $l . "\n", FILE_APPEND | LOCK_EX);
}
function state() { global $state_file; $s = json_decode((string) @file_get_contents($state_file), true); return is_array($s) ? $s : null; }
function save_state($s) { global $state_file; @file_put_contents($state_file, json_encode($s), LOCK_EX); }
function connect() {
    global $ldap_url, $ldap_binddn, $ldap_bindpw;
    $l = ldap_connect($ldap_url); ldap_set_option($l, LDAP_OPT_PROTOCOL_VERSION, 3);
    return ($l and @ldap_bind($l, $ldap_binddn, $ldap_bindpw)) ? $l : null;
}
function admin_exists($l) {
    global $admin_group;
    $s = @ldap_read($l, $admin_group, "(objectClass=*)", array("member"));
    $e = $s ? ldap_get_entries($l, $s) : array("count" => 0);
    return ($e[0]["member"]["count"] ?? 0) > 0;
}
function is_open($l) {
    $s = state();
    return $s and empty($s["used"]) and time() < ($s["expires"] ?? 0) and ($s["attempts"] ?? 0) < 10 and $l and !admin_exists($l);
}
$l = connect();
if (isset($_GET["status"])) { header("Content-Type: application/json"); echo json_encode(array("open" => (bool) is_open($l))); exit; }
$back = function ($err) { header("Location: /sso/login_new.html?error=" . urlencode($err)); exit; };
if ($_SERVER["REQUEST_METHOD"] !== "POST") { $back("closed"); }
if (!$l) { $back("directory"); }
if (!is_open($l)) { audit_line("firstadmin", "closed"); $back("closed"); }

$s = state();
$code = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string) ($_POST["code"] ?? "")));
if (!hash_equals($s["hash"], hash("sha256", $code))) {
    $s["attempts"] = ($s["attempts"] ?? 0) + 1; save_state($s);
    audit_line("firstadmin", "wrongcode"); sleep(2); $back("code");
}
$name = (string) ($_POST["name"] ?? ""); $pw = (string) ($_POST["password"] ?? "");
if (!preg_match('/^[a-z][a-z0-9._-]*$/', $name)) { $back("name"); }
if ($pw !== (string) ($_POST["password2"] ?? "")) { $back("differ"); }
if (strlen($pw) < 12) { $back("short"); }

$dn = "uid=" . ldap_escape($name, "", LDAP_ESCAPE_DN) . "," . $ldap_user_base;
$exists = ($r = @ldap_read($l, $dn, "(objectClass=*)", array("1.1"))) and ldap_count_entries($l, $r) == 1;
if (!$exists) {
    $entry = array("objectclass" => array("inetOrgPerson"), "uid" => $name, "cn" => $name, "sn" => $name,
                   "description" => "LDAP ToolBox administrator");
    $gid = "";
    if (!empty($create_primary_group)) {
        $g = @ldap_read($l, $create_primary_group, "(objectClass=*)", array("gidNumber"));
        $ge = $g ? ldap_get_entries($l, $g) : array("count" => 0);
        $gid = $ge[0]["gidnumber"][0] ?? "";
    }
    if ($gid !== "") {
        if (!function_exists("numbering_take")) { require_once(file_exists("/opt/ltb-toolbox/service-desk/lib/numbering.inc.php") ? "/opt/ltb-toolbox/service-desk/lib/numbering.inc.php" : __DIR__ . "/numbering.inc.php"); }
        $num = numbering_take($l, !empty($numbering_base) ? "cn=users," . $numbering_base : "", "uidNumber",
                              intval($create_uidnumber_min ?? 1000000), intval($create_uidnumber_max ?? 1999999), $ldap_base);
        if ($num === "") { $back("full"); }
        $entry["objectclass"] = array("inetOrgPerson", "posixAccount", "shadowAccount");
        $entry += array("uidNumber" => $num, "gidNumber" => $gid, "homeDirectory" => "/home/$name", "loginShell" => "/bin/bash");
    }
    if (!@ldap_add($l, $dn, $entry)) { audit_line("firstadmin", "createfailed"); $back("create"); }
    if (!@ldap_exop_passwd($l, $dn, "", $pw)) { @ldap_delete($l, $dn); audit_line("firstadmin", "passwordfailed"); $back("password"); }
}
foreach (array_filter(array_merge(array($admin_group), $create_default_groups ?? array())) as $g) {
    @ldap_mod_add($l, $g, array("member" => $dn));
    $p = @ldap_read($l, $g, "(objectClass=posixGroup)", array("1.1"));
    if ($p and ldap_count_entries($l, $p) == 1) { @ldap_mod_add($l, $g, array("memberUid" => $name)); }
}
if (!admin_exists($l)) { audit_line("firstadmin", "groupfailed"); $back("group"); }
$s["used"] = time(); save_state($s);
audit_line("firstadmin " . $name, "created");
# plugins that act on a new administrator: their hooks (executables), with the DN; the new administrator's own
# login and password go on the hook's stdin (NUL between them; never an argument) so a plugin that asks root to
# act can show who is asking; output not shown here
foreach (glob("/usr/local/lib/ltb-toolbox/hooks/admin-added.d/*") ?: array() as $h) {
    if (!is_executable($h)) { continue; }
    $hp = @proc_open(array($h, $dn), array(0 => array("pipe", "r"), 1 => array("file", "/dev/null", "w"), 2 => array("file", "/dev/null", "w")), $pipes);
    if (is_resource($hp)) { fwrite($pipes[0], $name . "\0" . $pw); fclose($pipes[0]); proc_close($hp); }
}
header("Location: /sso/login.html?setup=1");
