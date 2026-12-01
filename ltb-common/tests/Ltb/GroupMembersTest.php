<?php

require __DIR__ . '/../../vendor/autoload.php';

final class GroupMembersTest extends \Mockery\Adapter\Phpunit\MockeryTestCase
{
    public function test_attribute_by_kind_of_group(): void
    {
        $this->assertEquals("member", Ltb\GroupMembers::attributeFor(array("top", "groupOfMembers", "posixGroup")));
        $this->assertEquals("member", Ltb\GroupMembers::attributeFor(array("groupOfNames")));
        $this->assertEquals("uniqueMember", Ltb\GroupMembers::attributeFor(array("groupOfUniqueNames")));
        $this->assertEquals("memberUid", Ltb\GroupMembers::attributeFor(array("posixGroup")));
        $this->assertEquals("member", Ltb\GroupMembers::attributeFor(array("organizationalRole")));
    }

    public function test_location_leaves_out_the_entry_and_the_base(): void
    {
        $this->assertEquals("groups › departments",
            Ltb\GroupMembers::location("cn=sales,ou=departments,ou=groups,dc=example,dc=com", "dc=example,dc=com"));
        $this->assertEquals("", Ltb\GroupMembers::location("cn=x,dc=example,dc=com", "dc=example,dc=com"));
    }
}
