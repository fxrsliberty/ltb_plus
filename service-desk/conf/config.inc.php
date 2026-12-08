<?php
#==============================================================================
# LTB Service Desk
#
# Copyright (C) 2016 Clement OUDOT
# Copyright (C) 2016 LTB-project.org
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# GPL License: http://www.gnu.org/licenses/gpl.txt
#
#==============================================================================

#==============================================================================
# All the default values are kept here, you should not modify it but use
# config.inc.local.php file instead to override the settings from here.
#==============================================================================

# Authentication
$require_auth = true;
$auth_type = "ldap"; # "ldap" or "header"
#$auth_header_name_user = "Auth-User";

# LDAP
$ldap_type = "openldap";
# OpenLDAP without pwdAccountDisabled (stock 2.6): disabled = permanent lock + member of this group
# (groupOfNames). Empty: upstream behaviour (needs pwdAccountDisabled).
$disabled_accounts_group = "";
$ldap_url = "ldap://localhost";
$ldap_starttls = false;
$ldap_binddn = "cn=manager,dc=example,dc=com";
$ldap_bindpw = "secret";
$ldap_base = "dc=example,dc=com";
$ldap_user_base = "ou=users,".$ldap_base;
$ldap_scope = "sub"; # possible values: sub, one, base
$ldap_user_filter = "(objectClass=inetOrgPerson)";
$ldap_login_attribute = "uid";
$ldap_login_filter = "(&$ldap_user_filter($ldap_login_attribute={login}))";
$ldap_ppolicy_filter = "(objectClass=pwdPolicy)";
$ldap_ppolicy_name_attribute = "cn";
$ldap_size_limit = 100;
#$ldap_default_ppolicy = "cn=default,ou=ppolicy,dc=example,dc=com";
#$ldap_network_timeout = 10;
$ldap_page_size = 0;

$ldap_group_base = "ou=groups,".$ldap_base;
$ldap_group_filter = "(objectClass=groupOfNames)";
$ldap_group_member_attribute = "member";
$ldap_group_size_limit = $ldap_size_limit;
# Group management (group list, group page with its members, add/remove members from the group page)
# Groups are searched below $ldap_group_base (subtree) with $ldap_group_filter: set the base to
# $ldap_base to manage groups in every branch.
$use_groupmanagement = false;
# Attributes shown on the group page
$display_group_items = array('fullname', 'description');
# Groups whose members may be added but never removed here (e.g. a staff group used for access rules)
$ldap_group_addonly = array();
# Member value kept in a group that must have at least one member (groupOfNames): added when the last
# real member is removed, dropped again when a real member is added. Empty: no placeholder.
#$ldap_group_placeholder_member = "cn=nobody,ou=groups,dc=example,dc=com";
$ldap_group_placeholder_member = "";
# true: the placeholder stays in every group (hidden on the group page); false: only while the group is empty
$ldap_group_placeholder_always = false;
# Most members listed on a group page
$group_members_display_limit = 1000;
# Settings page: members of $settings_group change the on/off switches (use_*) from the web. Values
# are stored as JSON in $settings_file (writable by the web server) and applied after these files.
$use_settings = false;
$settings_group = "";
# Roles: members of $admin_group (default: $settings_group) may use every feature; other operators allowed
# to sign in (see $ldap_login_filter) may not use features listed here as "admin" (also set on the
# Settings page). Settings and Directory Tree editing are always for administrators only.
#$admin_group = "cn=admins,ou=groups,dc=example,dc=com";
$feature_roles = array();
$settings_file = "/var/lib/service-desk/settings.json";
# Color themes installed for every page (the LDAP ToolBox installer fills these): $themes lists them,
# $theme is the one in use until an administrator picks another on the Settings page (Dashboards)
$themes = array();
$theme = "";

# Create groups (needs $use_groupmanagement; the bind account needs write access to the branches)
$use_creategroup = false;
$create_group_objectclass = array('top', 'groupOfNames');
# Branches offered for a new group, DN => label; empty: $ldap_group_base only
$create_group_branches = array();
# Allowed group names
$create_group_name_pattern = '/^[A-Za-z0-9][A-Za-z0-9._-]*$/';
# Give new groups a number (posixGroup): one above the highest in use below $create_group_gidnumber_base,
# inside [min, max]; numbers outside the range are ignored.
# A createGroup before-hook may change the entry, number included (e.g. to never reuse numbers).
$create_group_gidnumber = false;
$create_group_gidnumber_base = "";   # empty: $ldap_base
$create_group_gidnumber_min = 2000000;
$create_group_gidnumber_max = 2999999;
# Delete groups. Refused for add-only groups, for these groups, and while an account has the group as its
# primary group (same number).
$use_deletegroup = false;
$ldap_group_nodelete = array();

# Override LDAP password policy configuration
#$ldap_lockout_duration = 3600; # 1 hour
#$ldap_password_max_age = 7889400; # 3 months

# How display attributes
$attributes_map = array(
    'businesscategory' => array( 'attribute' => 'businesscategory', 'faclass' => 'briefcase', 'type' => 'text' ),
    'carlicense' => array( 'attribute' => 'carlicense', 'faclass' => 'car', 'type' => 'text' ),
    'created' => array( 'attribute' => 'createtimestamp', 'faclass' => 'clock-o', 'type' => 'date' ),
    'description' => array( 'attribute' => 'description', 'faclass' => 'info-circle', 'type' => 'text' ),
    'displayname' => array( 'attribute' => 'displayname', 'faclass' => 'user-circle', 'type' => 'text' ),
    'employeenumber' => array( 'attribute' => 'employeenumber', 'faclass' => 'hashtag', 'type' => 'text' ),
    'employeetype' => array( 'attribute' => 'employeetype', 'faclass' => 'id-badge', 'type' => 'text' ),
    'fax' => array( 'attribute' => 'facsimiletelephonenumber', 'faclass' => 'fax', 'type' => 'tel', 'dtorder' => 'disable' ),
    'firstname' => array( 'attribute' => 'givenname', 'mandatory' => array("all"), 'faclass' => 'user-o', 'type' => 'text' , 'dtorder' => 'disable' ),
    'fullname' => array( 'attribute' => 'cn', 'faclass' => 'user-circle', 'type' => 'text' ),
    'gidnumber' => array( 'attribute' => 'gidnumber', 'faclass' => 'hashtag', 'type' => 'text' ),
    'grouplocation' => array( 'attribute' => 'grouplocation', 'faclass' => 'sitemap', 'type' => 'text' ),
    'l' => array( 'attribute' => 'l', 'faclass' => 'globe', 'type' => 'text' ),
    'lastname' => array( 'attribute' => 'sn', 'mandatory' => array("all"), 'faclass' => 'user-o', 'type' => 'text' ),
    'mail' => array( 'attribute' => 'mail', 'faclass' => 'envelope-o', 'type' => 'mailto', 'multivalued' => true ),
    'mailquota' => array( 'attribute' => 'gosamailquota', 'faclass' => 'pie-chart', 'type' => 'bytes' ),
    'manager' => array( 'attribute' => 'manager', 'faclass' => 'user-circle-o', 'type' => 'dn_link', 'dtorder' => 'disable' ),
    'mobile' => array( 'attribute' => 'mobile', 'faclass' => 'mobile', 'type' => 'tel', 'dtorder' => 'disable' ),
    'modified' => array( 'attribute' => 'modifytimestamp', 'faclass' => 'clock-o', 'type' => 'date' ),
    'organization' => array( 'attribute' => 'o', 'faclass' => 'building', 'type' => 'text' ),
    'organizationalunit' => array( 'attribute' => 'ou', 'faclass' => 'building-o', 'type' => 'text' ),
    'department' => array( 'attribute' => 'departmentnumber', 'faclass' => 'building', 'type' => 'text' ),
    'owner' => array( 'attribute' => 'owner', 'faclass' => 'user-circle', 'type' => 'dn_link', 'dtorder' => 'disable' ),
    'pager' => array( 'attribute' => 'pager', 'faclass' => 'mobile', 'type' => 'tel' , 'dtorder' => 'disable' ),
    'phone' => array( 'attribute' => 'telephonenumber', 'faclass' => 'phone', 'type' => 'tel', 'dtorder' => 'disable' ),
    'postaladdress' => array( 'attribute' => 'postaladdress', 'faclass' => 'map-marker', 'type' => 'address' ),
    'postalcode' => array( 'attribute' => 'postalcode', 'faclass' => 'globe', 'type' => 'text' ),
    'secretary' => array( 'attribute' => 'secretary', 'faclass' => 'user-circle-o', 'type' => 'dn_link' ),
    'state' => array( 'attribute' => 'st', 'faclass' => 'globe', 'type' => 'text' ),
    'street' => array( 'attribute' => 'street', 'faclass' => 'map-marker', 'type' => 'text' ),
    'title' => array( 'attribute' => 'title', 'faclass' => 'certificate', 'type' => 'text' ),
);

# Directory specific attributes
$openldap_attributes_map = array(
    'authtimestamp' => array( 'attribute' => 'authtimestamp', 'faclass' => 'lock', 'type' => 'date' ),
    'identifier' => array( 'attribute' => 'uid', 'mandatory' => array("all"), 'faclass' => 'user-o', 'type' => 'text' ),
    'pwdaccountlockedtime' => array( 'attribute' => 'pwdaccountlockedtime', 'faclass' => 'lock', 'type' => 'date' ),
    'pwdchangedtime' => array( 'attribute' => 'pwdchangedtime', 'faclass' => 'lock', 'type' => 'date', 'sort' => 'descending' ),
    'pwdfailuretime' => array( 'attribute' => 'pwdfailuretime', 'faclass' => 'lock', 'type' => 'date', 'sort' => 'descending' ),
    'pwdgraceusetime' => array( 'attribute' => 'pwdgraceusetime', 'faclass' => 'lock', 'type' => 'date' ),
    'pwdhistory' => array( 'attribute' => 'pwdhistory', 'faclass' => 'lock', 'type' => 'pwdhistory' ),
    'pwdlastsuccess' => array( 'attribute' => 'pwdlastsuccess', 'faclass' => 'lock', 'type' => 'date' ),
    'pwdpolicysubentry' => array( 'attribute' => 'pwdpolicysubentry', 'faclass' => 'lock', 'type' => 'ppolicy_dn' ),
    'starttime' => array( 'attribute' => 'pwdstarttime', 'faclass' => 'lock', 'type' => 'date' ),
    'endtime' => array( 'attribute' => 'pwdendtime', 'faclass' => 'lock', 'type' => 'date' ),
);
$activedirectory_attributes_map = array(
    'authtimestamp' => array( 'attribute' => 'lastlogon', 'faclass' => 'lock', 'type' => 'ad_date' ),
    'identifier' => array( 'attribute' => 'samaccountname', 'mandatory' => array("all"), 'faclass' => 'user-o', 'type' => 'text' ),
    'pwdaccountlockedtime' => array( 'attribute' => 'lockouttime', 'faclass' => 'lock', 'type' => 'ad_date' ),
    'pwdchangedtime' => array( 'attribute' => 'pwdlastset', 'faclass' => 'lock', 'type' => 'ad_date' ),
    'pwdfailuretime' => array( 'attribute' => 'badpasswordtime', 'faclass' => 'lock', 'type' => 'ad_date' ),
    'endtime' => array( 'attribute' => 'accountexpires', 'faclass' => 'lock', 'type' => 'ad_date' ),
);

# List of values
// Static lists: key/values in configuration file
$attributes_static_list = array();
// $attributes_static_list['title'] = array( 'Mr' => 'Mister', 'Mrs' => 'Misses' );

// LDAP lists: key/values returned by an LDAP search
$attributes_list = array();
// $attributes_list['organizationalunit'] = array('base'=>'ou=services,dc=example,dc=com', 'filter'=>'(objectClass=organizationalUnit)', 'key'=>'description', 'value'=>'ou');

# DN Link
$dn_link_label_attributes = array("cn");
#$dn_link_search_display_macro = "%fullname% (%mail%)";
$dn_link_search_min_chars = 3;
$dn_link_search_size_limit = 10;

# Search
$search_attributes = array('uid', 'cn', 'mail');
$search_use_substring_match = true;
$search_result_items = array('identifier', 'mail', 'mobile');
$search_result_group_items = array('fullname','description');
$search_result_title = "fullname";
$search_result_sortby = "lastname";
$search_result_linkto = array("fullname");
$search_result_show_undefined = true;
$search_result_truncate_value_after = 20;

$datatables_page_length_choices = array(10, 25, 50, 100, -1);
$datatables_page_length_default = 10;
$datatables_print_all = true;
$datatables_print_page = true;
$datatables_auto_print = true;

$display_items = array('identifier', 'firstname', 'lastname', 'department', 'title', 'businesscategory', 'employeenumber', 'employeetype', 'mail', 'mailquota', 'phone', 'mobile', 'fax', 'postaladdress', 'street', 'postalcode', 'l', 'state', 'organizationalunit', 'organization', 'manager', 'secretary' );
$display_title = "fullname";
$display_show_undefined = false;
$display_password_items = array('pwdchangedtime', 'pwdfailuretime', 'pwdhistory', 'pwdpolicysubentry', 'authtimestamp', 'pwdgraceusetime', 'starttime', 'endtime', 'created', 'modified');
$display_password_expiration_date = true;

# Features

$use_checkpassword = true;
$use_checkpasswordhistory = false;

$use_resetpassword = true;
$use_resetpassword_resetchoice = true;
$resetpassword_reset_default = true;

$show_lockstatus = true;
$use_unlockaccount = true;
$use_unlockcomment = false;
$use_unlockcomment_required = false;
$use_lockaccount = true;

$use_lockcomment = false;
$use_lockcomment_required = false;

$show_expirestatus = true;

$use_searchlocked = true;

$use_searchdisabled = true;

$use_searchexpired = true;

$use_searchwillexpire = true;
$willexpiredays = 14;

$use_searchidle = true;
$idledays = 60;

$use_enableaccount = false;
$use_disableaccount = false;
$show_enablestatus = false;

$use_enablecomment = false;
$use_enablecomment_required = false;
$use_disablecomment = false;
$use_disablecomment_required = false;

$show_validitystatus = true;
$use_updatestarttime = true;
$use_updateendtime = true;
$use_searchinvalid = true;

$use_searchall = true;

$samba_mode = false;
$samba_options=[];
# Set password min/max age in Samba attributes
#$samba_options['min_age'] = 5;
#$samba_options['max_age'] = 45;
#$samba_options['expire_days'] = 90;

## Edition

$use_update = true;
$update_items = array('firstname', 'lastname', 'title', 'businesscategory', 'employeenumber', 'employeetype', 'mail', 'phone', 'mobile', 'fax', 'postaladdress', 'street', 'postalcode', 'l', 'state', 'organizationalunit', 'organization', 'manager', 'secretary');
# the full name goes to displayName: cn is the entry's naming attribute (cn=first.last on some directories) and must not be rewritten
$update_items_macros = array('displayname' => '%firstname% %lastname%');

$use_rename = true;
$rename_items = array('identifier');

$use_create = true;
$create_items = array('identifier', 'firstname', 'lastname', 'mail');
$create_objectclass = array('top', 'person', 'organizationalPerson', 'inetOrgPerson');
$create_dn_items = array('identifier');
$create_branch_type = "base";
# "contexts": the create forms offer the branches that already hold that type of entry (people for a
# person, groups for a group), found from the directory, and accept only those
#$create_branch_type = "contexts";
# Directory Tree dashboard: browse the whole directory and see each entry's attributes (signed-in
# operators; passwords never shown, binary values by size)
$use_directorytree = false;
# Create entry: "Container" type (an organizational unit inside an existing people or group container)
$use_createcontext = false;
$create_person_filter = "(|(objectClass=inetOrgPerson)(objectClass=posixAccount))";
$create_base = $ldap_user_base;
#$create_list = array('base'=>'ou=organizations,dc=my-domain,dc=com', 'filter'=>'(objectClass=organizationalUnit)', 'key'=>'entrydn', 'value'=>'description');
#$create_staticlist = array('ou=orga,dc=example,dc=com' => 'Organization A', 'ou=orgb,dc=example,dc=com' => 'Organization B');
# Identifier built from the first and last name on creation: "" (typed by the operator), "first.last",
# "f.last", "firstlast", "flast", "last.first" or "first_last". Lowercase, accents removed; a number is
# added when the identifier is already taken (alice.adams2). Can be changed on the Settings page.
$create_identifier_format = "";
# first and last names typed all lower or all upper case are capitalised (mixed case is kept as typed)
$name_fix_case = true;
# Linux (posix) login for every new account: posixAccount + shadowAccount, the next free uidNumber in
# the range, the primary group's gidNumber, home directory (%uid% = the identifier) and shell
$create_posix_account = false;
# High-water counters (numbers never given out twice): entries cn=users / cn=groups / cn=services below
# this DN hold the last number given out (uidNumber, gidNumber, uidNumber). Empty: highest in use + 1.
$numbering_base = "";
# Directory Tree: subtrees never shown or opened (the numbering counters are always hidden: changing
# them by hand could give out a number twice)
$directorytree_hidden = array();
# Number blocks (directory numbers stay far above every machine's own 0-65535): users 1000000-1999999,
# groups 2000000-2999999, service accounts with a Linux login 3000000-3999999
$create_uidnumber_min = 1000000;
$create_uidnumber_max = 1999999;
$create_service_uidnumber_min = 3000000;
$create_service_uidnumber_max = 3999999;
$create_primary_group = "";
$create_home_pattern = "/home/%uid%";
$create_login_shell = "/bin/bash";
# Department groups: groups inside this container are departments; a member's departmentNumber is kept
# in step with them (the group's name). Empty: off.
$department_groups_base = "";
# Groups every new person joins (group DNs), e.g. an "everyone" group
$create_default_groups = array();
# Photo on the create form, stored in $photo_ldap_attribute (White Pages shows the same attribute in its
# gallery): JPEG, PNG or WebP up to $photo_max_bytes, scaled to at most $photo_max_px and saved as JPEG
$create_photo = false;
# Change or remove photos on the account page
$use_updatephoto = false;
$photo_ldap_attribute = "jpegPhoto";
$photo_max_bytes = 2000000;
$photo_max_px = 480;
$create_items_macros = array('fullname' => '%firstname% %lastname%');

$use_delete = true;

$use_groupmembership = true;

# Local password policy
# This is applied before directory password policy
# Minimal length
$pwd_min_length = 0;
# Maximal length
$pwd_max_length = 0;
# Minimal lower characters
$pwd_min_lower = 0;
# Minimal upper characters
$pwd_min_upper = 0;
# Minimal digit characters
$pwd_min_digit = 0;
# Minimal special characters
$pwd_min_special = 0;
# Definition of special characters
$pwd_special_chars = "^a-zA-Z0-9";
# Forbidden characters
#$pwd_forbidden_chars = "@%";
# Check that password is different than login
$pwd_diff_login = true;
# Forbidden words which must not appear in the password
$pwd_forbidden_words = array();
# Forbidden ldap fields
# Respective values of the user's entry must not appear in the password
# example: $pwd_forbidden_ldap_fields = array('cn', 'givenName', 'sn', 'mail');
$pwd_forbidden_ldap_fields = array();
# Complexity: number of different class of character required
$pwd_complexity = 0;
# use pwnedpasswords api v2 to securely check if the password has been on a leak
$use_pwnedpasswords = false;
# show password entropy bar (require php zxcvbn module)
$pwd_display_entropy = false;
# enforce password entropy check
$pwd_check_entropy = false;
# minimum entropy level required (when $pwd_check_entropy enabled)
$pwd_min_entropy = 3;
# Show policy constraints message:
# always
# never
# onerror
$pwd_show_policy = "never";
# Position of password policy constraints message:
# above - the form
# below - the form
$pwd_show_policy_pos = "above";

# disallow use of the only special character as defined in `$pwd_special_chars` at the beginning and end
$pwd_no_special_at_ends = false;

## Mail
# LDAP mail attribute
$mail_attributes = array( "mail", "gosaMailAlternateAddress", "proxyAddresses" );
# Get mail address directly from LDAP (only first mail entry)
# Who the email should come from
$mail_from = "admin@example.com";
$mail_from_name = "Service Desk";
$mail_signature = "";
# Notify users anytime their password is changed
$notify_on_change = false;
# Attribute containing user name - used in mail
$mail_username_attribute =  "cn";
# List of mail addresses of administrators to be notified of password changes
#$notify_admin_by_mail_list = array( 'a@example.com','b@example.com' 'c@example.com');
# HTTP header bearing mail of administrator to be notified of password changes
#$header_name_notify_admin_by_mail='ADMIN_MAIL';
# PHPMailer configuration (see https://github.com/PHPMailer/PHPMailer)
$mail_sendmailpath = '/usr/sbin/sendmail';
$mail_protocol = 'smtp';
$mail_smtp_debug = 0;
$mail_debug_format = 'error_log';
$mail_smtp_host = 'localhost';
$mail_smtp_auth = false;
$mail_smtp_user = '';
$mail_smtp_pass = '';
$mail_smtp_port = 25;
$mail_smtp_timeout = 30;
$mail_smtp_keepalive = false;
$mail_smtp_secure = 'tls';
$mail_smtp_autotls = true;
$mail_smtp_options = array();
$mail_contenttype = 'text/plain';
$mail_wordwrap = 0;
$mail_charset = 'utf-8';
$mail_priority = 3;

# Language
$lang = "en";
$allowed_lang = array();
$date_specifiers = "%Y-%m-%d %H:%M:%S (%Z)";
$js_date_specifiers = "YYYY-MM-DD HH:mm:ss (Z)";
$date_timezone = "UTC";

# Graphics
$logo = "images/ltb_sd_logo.png";
#$background_image = "images/custom-background.png";
$favicon = "images/ltb_sd_icon.png";
$logo_menu = $favicon;
$custom_css = "";
$display_footer = true;
#$logout_link = "http://auth.example.com/logout";
$fake_password_inputs = false;

# Customized template directory: to override some templates files
$custom_tpl_dir = "";

# Audit
# On by default: who did what, when (rotate it with logrotate: packaging/logrotate example)
$audit_log_file = "/var/log/service-desk/audit.log";
$use_showauditlog = false;
$audit_log_days = 5;
$audit_log_items = array('date','ip','user_dn','done_by','action','result','comment');
$audit_log_sortby = "date";
$audit_log_reverse = true;
$audit_log_truncate_value_after = 40;
#$header_name_audit_admin = "AUTH_USER";

# Debug mode
$debug = false;

$debug_level = E_ALL & ~E_NOTICE & ~E_STRICT & ~E_DEPRECATED & ~E_WARNING;

# Hooks

# hook_login_attribute: LDAP attribute used as identifier to send to the script or function
$hook_login_attribute = "uid";
#$hook_config = array(
#    "passwordReset" => array(
#        "before" => array(
#            "externalScript" => "/usr/share/service-desk/hook.sh",
#            "function" => "hookFunction",
#            "displayError" => false,
#            "encodebase64" => false,
#            "ignoreError" => false
#        ),
#        "after" => array(
#            "externalScript" => "/usr/share/service-desk/hook.sh",
#            "function" => "hookFunction",
#            "displayError" => false,
#            "encodebase64" => false
#        )
#    ),
#    "passwordCheck" => array(),
#    "passwordLock" => array(),
#    "passwordUnlock" => array(),
#    "accountEnable" => array(),
#    "accountDisable" => array(),
#    "updateValidityDates" => array(),
#    "createAccount" => array(),
#    "updateAccount" => array(),
#    "deleteAccount" => array(),
#    "renameAccount" => array()
#);
#
# Hook entrypoints:
# passwordReset, passwordLock,...: entrypoints triggering hooks
#  * passwordCheck:       input: login, new password
#  * passwordReset:       input: login, new password
#  * passwordLock:        input: login
#  * passwordUnlock:      input: login
#  * accountEnable:       input: login
#  * accountDisable:      input: login
#  * updateValidityDates: input: login, start date, end date
#  * createAccount:       input: dn, ldap entry
#  * updateAccount:       input: dn, ldap entry
#  * deleteAccount:       input: login
#  * renameAccount:       input: login, dn, new_rdn, parent)
#
# Hook outputs:
# * general external script output: first line: error message
# * general external script return code: 0 is a success, any other value means an error
# * general function return values: return code, error message
# * for createAccount:
#   * for step=before external script, the expected output is: first line: error message, second line: dn, all other lines: ldap entry in json format
#   * for step=before function, the expected returned values are: return code, error message, dn, ldap entry
# * for updateAccount:
#   * for step=before external script, the expected output is: first line: error message, all other lines: ldap entry in json format
#   * for step=before function, the expected returned values are: return code, error message, ldap entry
# * for renameAccount:
#   * for step=before external script, the expected output is: first line: error message, second line: dn, all other lines: JSON document with 'new_rdn' and 'parent' keys
#   * for step=before function, the expected returned values are: return code, error message, dn, array with 'new_rdn' and 'parent' keys
#
# Hook steps:
# * before: before the entrypoint
# * after: after the entrypoint
#
# Hook parameters:
# * externalScript: path of the script that is called. "before" script or function should return 0, else action will be aborted, unless error is ignored
# * function: the hook can also be a function. Write your own file.php in hooks/ directory
# * displayError: display an error if the script or function returns an error
# * ignoreError: only for before hooks, ignore error returned by the script or function
# * encodebase64: passwordReset and passwordCheck entrypoints only, encode the password in base64 before sending it
$hook_config = array();

# The name of an HTTP Header that may hold a reference to an extra config file to include.
#$header_name_extra_config="SSP-Extra-Config";

# Cache directory
#$smarty_compile_dir = "/var/cache/service-desk/templates_c";
#$smarty_cache_dir = "/var/cache/service-desk/cache";

# Smarty debug mode - will popup debug information on web interface
# and add many smarty debug messages in error logs
$smarty_debug = false;

# Allow to override current settings with local configuration
if (file_exists (dirname (__FILE__) . '/config.inc.local.php')) {
    include dirname (__FILE__) . '/config.inc.local.php';
}

# Smarty
if (!defined("SMARTY")) {
    define("SMARTY", "/usr/share/php/smarty3/Smarty.class.php");
}

# Allow to override current settings with an extra configuration file, whose reference is passed in HTTP_HEADER $header_name_extra_config
if (isset($header_name_extra_config)) {
    $extraConfigKey = "HTTP_".strtoupper(str_replace('-','_',$header_name_extra_config));
    if (array_key_exists($extraConfigKey, $_SERVER)) {
        $extraConfig = preg_replace("/[^a-zA-Z0-9-_]+/", "", htmlspecialchars($_SERVER[$extraConfigKey]));
        if (strlen($extraConfig) > 0 && file_exists (__DIR__ . "/config.inc.".$extraConfig.".php")) {
            require  __DIR__ . "/config.inc.".$extraConfig.".php";
        }
    }
}

# Get $notify_admin_by_mail from header $header_name_notify_admin_by_mail
if (isset($header_name_notify_admin_by_mail)) {
    # cgi header passing
    $cgi_admin_by_mail_var='HTTP_'.strtoupper(str_replace('-','_',$header_name_notify_admin_by_mail));
    if (array_key_exists($cgi_admin_by_mail_var, $_SERVER))
    {
        $notify_admin_by_mail=filter_var($_SERVER[$cgi_admin_by_mail_var], FILTER_VALIDATE_EMAIL);
    }
}

?>
