<?php

require __DIR__ . '/../../vendor/autoload.php';

final class DepartmentsTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    public function test_group_name_only_below_the_department_base(): void
    {
        $base = "ou=departments,ou=groups,dc=example,dc=com";
        $this->assertEquals("sales", Ltb\Departments::groupName("cn=sales,ou=departments,ou=groups,dc=example,dc=com", $base));
        $this->assertEquals("sales", Ltb\Departments::groupName("CN=sales, OU=Departments,ou=groups,dc=example,dc=com", $base));
        $this->assertEquals("", Ltb\Departments::groupName("cn=staff,ou=groups,dc=example,dc=com", $base));
        $this->assertEquals("", Ltb\Departments::groupName("cn=sales,ou=departments,ou=groups,dc=example,dc=com", ""));
    }
}
