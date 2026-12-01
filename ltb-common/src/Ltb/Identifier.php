<?php

namespace Ltb;

/**
 * Account identifier (uid) built from the first and last name: first.last, f.last, ...
 */
class Identifier
{
    /** format => example; "" = typed by the operator */
    public static function formats(): array
    {
        return array("" => "", "first.last" => "john.smith", "f.last" => "j.smith", "firstlast" => "johnsmith",
                     "flast" => "jsmith", "last.first" => "smith.john", "first_last" => "john_smith");
    }

    /** lowercase ASCII letters, digits and hyphens: accents become plain letters, spaces and apostrophes go */
    public static function part(string $s): string
    {
        $s = trim($s);
        if (class_exists('Normalizer')) { $s = \Normalizer::normalize($s, \Normalizer::FORM_D); }
        $s = preg_replace('/\p{Mn}+/u', '', $s);
        $t = @iconv('UTF-8', 'ASCII//TRANSLIT', $s); if ($t !== false) { $s = $t; }
        $s = strtolower($s);
        $s = preg_replace('/[\s_]+/', '-', $s);
        $s = preg_replace('/[^a-z0-9-]/', '', $s);
        return trim(preg_replace('/-+/', '-', $s), '-');
    }

    public static function build(string $format, string $first, string $last): string
    {
        $f = self::part($first); $l = self::part($last);
        if ($l === "" or ($f === "" and $format !== "")) { return ""; }
        $i = substr($f, 0, 1);
        switch ($format) {
            case "first.last": return "$f.$l";
            case "f.last":     return "$i.$l";
            case "firstlast":  return "$f$l";
            case "flast":      return "$i$l";
            case "last.first": return "$l.$f";
            case "first_last": return "{$f}_$l";
        }
        return "";
    }

    /** first free identifier in the directory: id, id2, id3, ... ("" when none) */
    public static function unique($ldap, string $base, string $attr, string $id): string
    {
        for ($n = 1; $n < 1000; $n++) {
            $try = $n == 1 ? $id : $id . $n;
            $s = @PhpLDAP::ldap_search($ldap, $base, "(" . $attr . "=" . ldap_escape($try, "", LDAP_ESCAPE_FILTER) . ")", array("1.1"));
            if ($s and PhpLDAP::ldap_count_entries($ldap, $s) == 0) { return $try; }
        }
        return "";
    }
}
