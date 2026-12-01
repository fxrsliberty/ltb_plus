{include 'toasts.tpl'}
{if $groupresult}<div class="alert {if $groupresult|strstr:'ok'}alert-success{else}alert-danger{/if}"><i class="fa fa-fw fa-info-circle"></i> {$msg_{$groupresult}}</div>{/if}

<div class="row">
  <div class="col-md-12">
    <div class="card mb-3 shadow">
      <div class="card-header text-bg-secondary">
        <i class="fa fa-fw fa-users"></i>
        {if $group.fullname}{$group.fullname[0]|escape}{else}{$dn|escape}{/if}
        {if $is_addonly}<span class="badge text-bg-warning ms-2" title="{$msg_groupaddonlyhelp}"><i class="fa fa-fw fa-lock"></i> {$msg_groupaddonly}</span>{/if}
      </div>
      <div class="card-body">
        <table class="table table-striped table-hover table-sm">
          {foreach $display_group_items as $item}
          <tr>
            <th class="text-end col-md-3"><i class="fa fa-fw fa-{$attributes_map.{$item}.faclass}"></i> {$msg_label_{$item}}</th>
            <td>{foreach $group.{$item} as $value}{$value|escape}<br>{foreachelse}<i class="text-secondary">{$msg_novalue|default:'-'}</i>{/foreach}</td>
          </tr>
          {/foreach}
          <tr>
            <th class="text-end col-md-3"><i class="fa fa-fw fa-sitemap"></i> {$msg_label_grouplocation}</th>
            <td>{$group_location|escape|default:'-'}<br><code class="small">{$dn|escape}</code></td>
          </tr>
        </table>
        {if $use_creategroup or $use_directorytree}
        <div class="text-end mb-2">{if $use_creategroup}<a class="btn btn-outline-success btn-sm" id="group-edit" href="index.php?page=updategroup&dn={$dn|escape:'url'}"><i class="fa fa-fw fa-pen-to-square"></i> {$msg_editgroup}</a>{/if}{if $use_directorytree} <a class="btn btn-outline-secondary btn-sm" id="show-in-tree" href="index.php?page=directorytree&dn={$dn|escape:'url'}"><i class="fa fa-fw fa-sitemap"></i> {$msg_treeshow}</a>{/if}</div>
        {/if}
        {if $use_deletegroup and !$is_addonly}
        <form method="post" action="index.php?page=deletegroup" class="text-end" onsubmit="return confirm('{$msg_groupdeleteconfirm|escape:'javascript'}');">
          <input type="hidden" name="dn" value="{$dn|escape}">
          <button type="submit" class="btn btn-outline-danger btn-sm"><i class="fa fa-fw fa-trash"></i> {$msg_deletegroup}</button>
        </form>
        {/if}
      </div>
    </div>

    <div class="card mb-3 shadow">
      <div class="card-header text-bg-secondary">
        <i class="fa fa-fw fa-user-friends"></i> {$msg_groupmembers} <span class="badge text-bg-light">{$members_count}</span>
      </div>
      <div class="card-body">
        {if $members_truncated}<div class="alert alert-warning">{$msg_groupmemberstruncated|replace:'%n':$group_members_display_limit}</div>{/if}

        {if $can_edit_members}
        <div id="group-dn" data-group-dn="{$dn|escape}"></div>
        <div class="input-group mb-3">
          <span class="input-group-text"><i class="fa fa-fw fa-user-plus"></i></span>
          <input type="text" class="form-control" id="group-member-search" placeholder="{$msg_groupaddmembersearch}" autocomplete="off" data-add="{$msg_groupaddsuggestion|escape}">
        </div>
        <div class="list-group mb-3" id="group-member-results"></div>
        {/if}

        <table class="table table-striped table-hover table-sm" id="group-members-table">
          <thead><tr><th>{$msg_label_fullname}</th><th>{$msg_label_identifier}</th>{if $can_edit_members}<th class="text-end"></th>{/if}</tr></thead>
          <tbody>
          {foreach $members as $member}
            <tr>
              <td>{if $member.found}<a href="index.php?page=display&dn={$member.dn|escape:'url'}">{$member.name|escape}</a>{else}<span class="text-danger" title="{$msg_groupmembermissing}"><i class="fa fa-fw fa-exclamation-triangle"></i> {$member.name|escape}</span>{/if}</td>
              <td>{$member.id|escape}</td>
              {if $can_edit_members}
              <td class="text-end">
                {if !$is_addonly}
                <button type="button" class="btn btn-outline-danger btn-sm group-member-remove" data-member-dn="{$member.dn|escape}" data-member-name="{$member.name|escape}"><i class="fa fa-fw fa-user-minus"></i> {$msg_groupremovemember}</button>
                {/if}
              </td>
              {/if}
            </tr>
          {foreachelse}
            <tr><td colspan="3"><i class="text-secondary">{$msg_groupnomembers}</i></td></tr>
          {/foreach}
          </tbody>
        </table>
      </div>
    </div>
  </div>
</div>
