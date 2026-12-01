<?php

namespace Ltb;

/**
 * Account photo: an image checked, scaled down and re-encoded as JPEG (which also drops camera
 * metadata such as location) before it is stored (jpegPhoto). Needs the GD extension.
 */
class Photo
{
    /** image bytes -> array(jpeg bytes or null, error key or ""); $orientation = EXIF orientation */
    public static function fromBytes(string $data, int $maxBytes, int $maxPx, int $orientation = 1): array
    {
        if (strlen($data) > $maxBytes) { return array(null, "phototoobig"); }
        $info = @getimagesizefromstring($data);
        if (!$info or !in_array($info[2], array(IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP), true)) { return array(null, "photonotimage"); }
        if (!function_exists('imagecreatefromstring')) { return array(null, "photonogd"); }
        $src = @imagecreatefromstring($data);
        if (!$src) { return array(null, "photonotimage"); }
        if ($orientation == 3) { $src = imagerotate($src, 180, 0); }
        elseif ($orientation == 6) { $src = imagerotate($src, -90, 0); }
        elseif ($orientation == 8) { $src = imagerotate($src, 90, 0); }
        $w = imagesx($src); $h = imagesy($src); $scale = min(1, $maxPx / max($w, $h));
        $nw = max(1, (int) round($w * $scale)); $nh = max(1, (int) round($h * $scale));
        $dst = imagecreatetruecolor($nw, $nh);
        imagefill($dst, 0, 0, imagecolorallocate($dst, 255, 255, 255));        // transparent PNG -> white
        imagecopyresampled($dst, $src, 0, 0, 0, 0, $nw, $nh, $w, $h);
        ob_start(); imagejpeg($dst, null, 85); $jpeg = ob_get_clean();
        return array($jpeg, "");
    }

    /** an uploaded file ($_FILES[...]) -> array(jpeg bytes or null, error key or ""); no file = (null, "") */
    public static function fromUpload($file, int $maxBytes, int $maxPx): array
    {
        if (!is_array($file) or ($file['error'] ?? UPLOAD_ERR_NO_FILE) === UPLOAD_ERR_NO_FILE) { return array(null, ""); }
        if ($file['error'] !== UPLOAD_ERR_OK or !is_uploaded_file($file['tmp_name'])) { return array(null, "photouploadfailed"); }
        if ($file['size'] > $maxBytes) { return array(null, "phototoobig"); }
        $data = file_get_contents($file['tmp_name']);
        $o = 1;
        $info = @getimagesizefromstring($data);
        if ($info and $info[2] === IMAGETYPE_JPEG and function_exists('exif_read_data')) {
            $o = (int) (@exif_read_data($file['tmp_name'])['Orientation'] ?? 1);
        }
        return self::fromBytes($data, $maxBytes, $maxPx, $o);
    }
}
