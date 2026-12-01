<?php

require __DIR__ . '/../../vendor/autoload.php';

use PHPUnit\Framework\Attributes\RunInSeparateProcess;

final class NumberingTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    private function inUse($mock, array $numbers): void
    {
        $e = array("count" => count($numbers));
        foreach ($numbers as $i => $n) { $e[$i] = array("uidnumber" => array("count" => 1, 0 => strval($n))); }
        $mock->shouldreceive('ldap_search')->andReturn("search");
        $mock->shouldreceive('ldap_get_entries')->with("ldap", "search")->andReturn($e);
    }

    private function counter($mock, ?int $last): void
    {
        $mock->shouldreceive('ldap_read')->andReturn("read");
        $mock->shouldreceive('ldap_get_entries')->with("ldap", "read")
             ->andReturn($last === null ? array("count" => 0) : array("count" => 1, 0 => array("uidnumber" => array("count" => 1, 0 => strval($last)))));
    }

    /** @runInSeparateProcess @preserveGlobalState disabled */
    #[RunInSeparateProcess]
    public function test_take_moves_the_counter_by_one(): void
    {
        $m = Mockery::mock('overload:Ltb\PhpLDAP');
        $this->counter($m, 1000005); $this->inUse($m, array(1000003, 5));
        $m->shouldreceive('ldap_modify_batch')->once()->with("ldap", "cn=people,cn=numbering,dc=example,dc=com", Mockery::on(function ($mods) {
            return $mods[0]["values"] === array("1000005") and $mods[1]["values"] === array("1000006");
        }))->andReturn(true);
        $this->assertEquals("1000006", Ltb\Numbering::take("ldap", "cn=people,cn=numbering,dc=example,dc=com", "uidNumber", 1000000, 1999999, "dc=example,dc=com"));
    }

    /** @runInSeparateProcess @preserveGlobalState disabled */
    #[RunInSeparateProcess]
    public function test_take_never_gives_a_number_in_use(): void
    {
        $m = Mockery::mock('overload:Ltb\PhpLDAP');
        $this->counter($m, 1000002); $this->inUse($m, array(1000010));
        $m->shouldreceive('ldap_modify_batch')->once()->andReturn(true);
        $this->assertEquals("1000011", Ltb\Numbering::take("ldap", "cn=c", "uidNumber", 1000000, 1999999, "dc=example,dc=com"));
    }

    /** @runInSeparateProcess @preserveGlobalState disabled */
    #[RunInSeparateProcess]
    public function test_take_retries_when_another_writer_moved_the_counter(): void
    {
        $m = Mockery::mock('overload:Ltb\PhpLDAP');
        $this->counter($m, 1000005); $this->inUse($m, array());
        $m->shouldreceive('ldap_modify_batch')->twice()->andReturn(false, true);
        $this->assertEquals("1000006", Ltb\Numbering::take("ldap", "cn=c", "uidNumber", 1000000, 1999999, "dc=example,dc=com"));
    }

    /** @runInSeparateProcess @preserveGlobalState disabled */
    #[RunInSeparateProcess]
    public function test_take_full_block_gives_nothing(): void
    {
        $m = Mockery::mock('overload:Ltb\PhpLDAP');
        $this->counter($m, 1000009); $this->inUse($m, array());
        $m->shouldreceive('ldap_modify_batch')->never();
        $this->assertEquals("", Ltb\Numbering::take("ldap", "cn=c", "uidNumber", 1000000, 1000009, "dc=example,dc=com"));
    }

    /** @runInSeparateProcess @preserveGlobalState disabled */
    #[RunInSeparateProcess]
    public function test_without_counter_highest_in_use_plus_one(): void
    {
        $m = Mockery::mock('overload:Ltb\PhpLDAP');
        $this->inUse($m, array(1000001, 1000007, 2000000));
        $m->shouldreceive('ldap_modify_batch')->never();
        $this->assertEquals("1000008", Ltb\Numbering::take("ldap", "", "uidNumber", 1000000, 1999999, "dc=example,dc=com"));
        $this->assertEquals("1000008", Ltb\Numbering::nextFree("ldap", "dc=example,dc=com", "uidNumber", 1000000, 1999999));
    }
}
