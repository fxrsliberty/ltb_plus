Group management
================

Group management adds a list of all groups, a page for each group with its members, and pages to
create and delete groups. Members are added and removed from the group page; the person-side page
(:doc:`groupmembership`) keeps working as before and uses the same API, hooks and audit.

.. tip:: The account used by Service Desk to bind needs write access to the group branches: to the
   ``member`` attribute for membership changes, and to add and delete entries below each branch
   offered for new groups.

Enable
------

.. code-block:: php

   $use_groupmanagement = true;
   # every group in every branch:
   $ldap_group_base = $ldap_base;

Groups are those found below ``$ldap_group_base`` (subtree) with ``$ldap_group_filter``.
Any group DN opens the group page, so links to groups (member lists, ``dn_link`` values) lead there.

Group page
----------

.. code-block:: php

   # attributes shown above the member list
   $display_group_items = array('fullname', 'description');
   # most members listed
   $group_members_display_limit = 1000;

Add-only groups
^^^^^^^^^^^^^^^

Groups whose members may be added here but never removed (for example a staff group used in access
rules, where removal belongs to an off-boarding process):

.. code-block:: php

   $ldap_group_addonly = array("cn=employees,ou=groups,dc=example,dc=com");

Placeholder member
^^^^^^^^^^^^^^^^^^

``groupOfNames`` requires at least one ``member``. A placeholder value keeps such a group valid when
its last real member is removed. It is never shown on the group page.

.. code-block:: php

   $ldap_group_placeholder_member = "cn=nobody,ou=users,dc=example,dc=com";
   # true: kept in every group; false: added only while the group is empty
   $ldap_group_placeholder_always = false;

Create a group
--------------

.. code-block:: php

   $use_creategroup = true;
   $create_group_objectclass = array('top', 'groupOfNames', 'posixGroup');
   # branches offered (DN => label); empty: $ldap_group_base
   $create_group_branches = array("ou=groups,dc=example,dc=com" => "Groups");
   $create_group_name_pattern = '/^[A-Za-z0-9][A-Za-z0-9._-]*$/';

The name must be unique among all groups. A first member is chosen through a directory search; it is
required unless a placeholder member is configured.

Group numbers
^^^^^^^^^^^^^

With ``posixGroup``, a new group gets the next number: one above the highest ``gidNumber`` in use
below ``$create_group_gidnumber_base`` (``$ldap_base`` when empty), never below the minimum. Numbers at
or above the maximum are ignored, so a reserved high range does not move the counter.

.. code-block:: php

   $create_group_gidnumber = true;
   $create_group_gidnumber_base = "";
   $create_group_gidnumber_min = 1000;
   $create_group_gidnumber_max = 60000;

A ``createGroup`` before-hook receives the DN and the entry and may change both, the number included
(for example to keep a high-water mark so numbers are never reused).

Delete a group
--------------

.. code-block:: php

   $use_deletegroup = true;
   # never deleted here (add-only groups are protected too)
   $ldap_group_nodelete = array("cn=admins,ou=groups,dc=example,dc=com");

Deletion is a POST from the group page with a confirmation. It is refused for protected groups and
while any account still uses the group as its primary group (same ``gidNumber``).

Hooks and audit
---------------

``createGroup`` (before/after: DN and entry, like ``createAccount``) and ``deleteGroup`` (before/after:
DN). Audit actions: ``creategroup``, ``deletegroup``; membership changes keep ``addusertogroup`` and
``removeuserfromgroup``.

Credits
-------

The group page layout and the search-to-add member picker take ideas from phpLDAPadmin
(https://github.com/leenooks/phpLDAPadmin, GNU GPL v2). No phpLDAPadmin code is included; this module
is original code under Service Desk's licence (GNU GPL v3).
