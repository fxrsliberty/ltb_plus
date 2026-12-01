<?php
/*
 * Names typed all in lower case or all in upper case are capitalised ("james" -> "James", "O'BRIEN" ->
 * "O'Brien", "smith-jones" -> "Smith-Jones"); a name typed in mixed case is kept as typed ("McDonald").
 * Used for the first and last name on Create entry and Edit when $name_fix_case is on (default).
 */
function name_fix_case($v) {
    $v = trim((string) $v);
    if ($v === "" or !preg_match('/\pL/u', $v)) { return $v; }
    if ($v !== mb_strtolower($v, 'UTF-8') and $v !== mb_strtoupper($v, 'UTF-8')) { return $v; }
    # a capital at the start and after a space, hyphen or apostrophe (O'Brien, Smith-Jones, De La Cruz)
    return preg_replace_callback("/(^|[\\s'’-])(\\pL)/u", function ($m) { return $m[1] . mb_strtoupper($m[2], 'UTF-8'); }, mb_strtolower($v, 'UTF-8'));
}
?>
