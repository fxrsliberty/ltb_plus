<?php
/*
 * Account photo -- moved to ltb-common (Ltb\\...); these names are kept so existing pages and hooks keep working.
 */
require_once(__DIR__ . "/../vendor/autoload.php");      # may be loaded from the configuration, before the application
function photo_from_upload($file, $max_bytes, $max_px) { return \Ltb\Photo::fromUpload($file, (int) $max_bytes, (int) $max_px); }
?>
