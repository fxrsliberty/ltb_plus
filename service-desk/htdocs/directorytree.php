<?php
/* Directory Tree dashboard (the tree is loaded by js/directory_tree.js through api/directory_tree.php) */
$smarty->assign("tree_base", $ldap_base);
# ?dn=<entry>: the tree opens with the entry's parents expanded and the entry selected (the API checks it)
$smarty->assign("tree_open", (string) ($_GET["dn"] ?? ""));
$smarty->assign("page_title", "directorytree");
# coming back from a Delete started in the tree: its result above the tree (the tree opens at the parent)
$tree_result = ""; $tree_ok = false;
foreach (array("deleteaccountresult", "groupresult", "contextresult") as $k) {
    $r = preg_replace('/[^a-z]/', '', (string) ($_GET[$k] ?? ""));
    if ($r !== "") { $tree_result = $messages[$r] ?? $r; $tree_ok = in_array($r, array("deleteok", "groupdeleteok", "contextdeleteok")); }
}
$smarty->assign("tree_result", $tree_result);
$smarty->assign("tree_result_ok", $tree_ok);
?>
