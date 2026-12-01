<?php

/*
 * Search entries in LDAP directory
 */

require_once("../conf/config.inc.php");
require __DIR__ . '/../vendor/autoload.php';


switch ($searchaction) {
    case "searchall":
        $smarty->assign("page_title", "allaccounts");
        break;
    case "searchallgroups":
        $smarty->assign("page_title", "allgroups");
        $smarty->assign("groupresult", preg_match("/^\\w+$/", $_GET["groupresult"] ?? "") ? $_GET["groupresult"] : "");
        break;
    case "searchdisabled":
        $smarty->assign("page_title", "disabledaccounts");
        break;
    case "searchexpired":
        $smarty->assign("page_title", "expiredaccounts");
        break;
    case "searchidle":
        $smarty->assign("page_title", "idleaccountstitle");
        break;
    case "searchinvalid":
        $smarty->assign("page_title", "invalidaccountstitle");
        break;
    case "searchlocked":
        $smarty->assign("page_title", "lockedaccounts");
        break;
    case "searchwillexpire":
        $smarty->assign("page_title", "willexpireaccountstitle");
        break;
    case "search":
        if (isset($_POST["search"]) and $_POST["search"]) {
            $result="";
            $smarty->assign("search_query", $_POST["search"]);
            # the whole directory: people are listed by the table below (search API); groups and containers
            # whose name or description matches are listed here, with where they are
            $smarty->assign("search_everywhere", true);
            [$sl, $sr] = $ldapInstance->connect();
            if ($sl) {
                require_once("../lib/contexts.inc.php");
                $q = ldap_escape(trim($_POST["search"]), "", LDAP_ESCAPE_FILTER);
                $hidden = array_filter(array_merge(($numbering_base ?? "") !== "" ? array($numbering_base) : array(), $directorytree_hidden ?? array()));
                $find = function ($filter, $attr) use ($sl, $ldap_base, $hidden) {
                    $s = @ldap_search($sl, $ldap_base, $filter, array($attr, "description"), 0, 200);
                    $e = $s ? ldap_get_entries($sl, $s) : array("count" => 0); $out = array();
                    for ($i = 0; $i < $e["count"]; $i++) {
                        foreach ($hidden as $h) { if (stripos($e[$i]["dn"], $h) !== false) { continue 2; } }
                        $p = ldap_explode_dn($e[$i]["dn"], 0); unset($p["count"]); array_shift($p);
                        $out[] = array("dn" => $e[$i]["dn"], "name" => $e[$i][$attr][0] ?? $e[$i]["dn"], "description" => $e[$i]["description"][0] ?? "",
                                       "location" => context_label(implode(",", $p), $ldap_base));
                    }
                    usort($out, function ($a, $b) { return strnatcasecmp($a["name"], $b["name"]); });
                    return $out;
                };
                $smarty->assign("search_groups", $find("(&" . $ldap_group_filter . "(|(cn=*$q*)(description=*$q*)))", "cn"));
                $smarty->assign("search_containers", $find("(&(objectClass=organizationalUnit)(|(ou=*$q*)(description=*$q*)))", "ou"));
            }

        } else {
            # an empty search resets: everyone (the account list), or the welcome page for whoever may not list them
            header("Location: index.php?page=" . (($use_searchall ?? false) ? "searchall" : "welcome"));
            exit;
        }
        break;
}

# the group list shows group columns (the data comes from the same column list in the search API)
$columns = ($searchaction === "searchallgroups") ? $search_result_group_items : $search_result_items;
if (! in_array($search_result_title, $columns)) array_unshift($columns, $search_result_title);
$smarty->assign("listing_columns", $columns);

?>
