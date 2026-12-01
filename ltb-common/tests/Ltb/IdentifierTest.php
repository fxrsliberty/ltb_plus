<?php

require __DIR__ . '/../../vendor/autoload.php';

final class IdentifierTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    public function test_part_removes_accents_spaces_and_apostrophes(): void
    {
        $this->assertEquals("zoe", Ltb\Identifier::part("Zoë"));
        $this->assertEquals("cote", Ltb\Identifier::part(" Côté "));
        $this->assertEquals("obrien", Ltb\Identifier::part("O'Brien"));
        $this->assertEquals("van-der-berg", Ltb\Identifier::part("van der  Berg"));
    }

    public function test_build_every_format(): void
    {
        $expect = array("first.last" => "zoe.cote", "f.last" => "z.cote", "firstlast" => "zoecote",
                        "flast" => "zcote", "last.first" => "cote.zoe", "first_last" => "zoe_cote");
        foreach ($expect as $format => $id) {
            $this->assertEquals($id, Ltb\Identifier::build($format, "Zoë", "Côté"), "format $format");
        }
    }

    public function test_build_needs_names_and_a_format(): void
    {
        $this->assertEquals("", Ltb\Identifier::build("first.last", "", "Smith"));
        $this->assertEquals("", Ltb\Identifier::build("first.last", "John", ""));
        $this->assertEquals("", Ltb\Identifier::build("", "John", "Smith"));
    }

    public function test_formats_list_has_typed_and_six_formats(): void
    {
        $f = Ltb\Identifier::formats();
        $this->assertArrayHasKey("", $f);
        $this->assertCount(7, $f);
    }
}
