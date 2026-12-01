<?php

require __DIR__ . '/../../vendor/autoload.php';

final class ContextsTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    public function test_label_is_path_from_the_root(): void
    {
        $this->assertEquals("departments › engineering › groups",
            Ltb\Contexts::label("ou=groups,ou=engineering,ou=departments,dc=example,dc=com", "dc=example,dc=com"));
        $this->assertEquals("dc=example,dc=com", Ltb\Contexts::label("dc=example,dc=com", "dc=example,dc=com"));
    }

    public function test_allowed_ignores_case_and_spaces(): void
    {
        $contexts = array("ou=people,dc=example,dc=com" => "people");
        $this->assertEquals("ou=people,dc=example,dc=com", Ltb\Contexts::allowed("OU=People, DC=example, dc=com", $contexts));
        $this->assertNull(Ltb\Contexts::allowed("ou=other,dc=example,dc=com", $contexts));
    }
}
