<?php

require __DIR__ . '/../../vendor/autoload.php';

final class PhotoTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    private function png(int $w, int $h): string
    {
        $im = imagecreatetruecolor($w, $h);
        ob_start(); imagepng($im); return ob_get_clean();
    }

    public function test_large_image_scaled_and_reencoded_as_jpeg(): void
    {
        if (!function_exists('imagecreatetruecolor')) { $this->markTestSkipped("no GD"); }
        list($jpeg, $err) = Ltb\Photo::fromBytes($this->png(1200, 600), 2000000, 480);
        $this->assertEquals("", $err);
        $info = getimagesizefromstring($jpeg);
        $this->assertEquals(IMAGETYPE_JPEG, $info[2]);
        $this->assertEquals(480, $info[0]);
        $this->assertEquals(240, $info[1]);
    }

    public function test_not_an_image_refused(): void
    {
        list($jpeg, $err) = Ltb\Photo::fromBytes("plain text", 2000000, 480);
        $this->assertNull($jpeg);
        $this->assertEquals("photonotimage", $err);
    }

    public function test_too_big_refused(): void
    {
        list($jpeg, $err) = Ltb\Photo::fromBytes(str_repeat("x", 100), 50, 480);
        $this->assertEquals("phototoobig", $err);
    }

    public function test_no_upload_is_not_an_error(): void
    {
        $this->assertEquals(array(null, ""), Ltb\Photo::fromUpload(array("error" => UPLOAD_ERR_NO_FILE), 100, 480));
    }
}
