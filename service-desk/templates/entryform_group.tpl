{* One form for creating and editing a group: $form_mode "create" or "edit" (same layout as the person form) *}
{if $form_mode == 'edit'}{$edit=true}{else}{$edit=false}{/if}
{include 'toasts.tpl'}
<div class="{if $edit}update{else}create{/if} row">
  <div class="col-md-2"></div>
  <div class="col-md-8">
    {if $groupresult}<div class="alert {if $groupresult == 'groupupdateok' or $groupresult == 'groupmoved'}alert-success{else}alert-danger{/if}"><i class="fa fa-fw fa-users"></i> {$msg_{$groupresult}}</div>{/if}
    <div class="card mb-3 shadow">
      <div class="card-header text-bg-secondary text-center">
        <p class="card-title">{if $edit}<i class="fa fa-fw fa-pen-to-square"></i> {$msg_editgroup}: {$form.name|escape}{else}<i class="fa fa-fw fa-circle-plus"></i> {$msg_createentry}{/if}</p>
      </div>
      <form method="post" action="index.php?page={if $edit}updategroup{else}creategroup{/if}">
      <input type="hidden" name="action" value="{if $edit}updategroup{else}creategroup{/if}">
      {if $edit}<input type="hidden" name="dn" value="{$dn|escape}"><input type="hidden" name="token" value="{$form_token}">{/if}
      <div class="card-body"><div class="container-fluid">
        {if !$edit}
        <div class="row align-items-center p-2" id="create_type">
          <div class="col-1 px-1"><i class="fa fa-fw fa-shapes"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_createtype}</div>
          <div class="col-md px-1"><div class="btn-group" role="group">
            <a class="btn btn-outline-success" href="index.php?page=create"><i class="fa fa-fw fa-user"></i> {$msg_createtype_person}</a>
            <a class="btn btn-success" href="index.php?page=creategroup"><i class="fa fa-fw fa-users"></i> {$msg_createtype_group}</a>
            {if $use_createcontext}<a class="btn btn-outline-success" href="index.php?page=createcontext"><i class="fa fa-fw fa-folder-tree"></i> {$msg_createtype_context}</a>{/if}
          </div></div>
        </div>
        {/if}
        <div class="row align-items-center p-2 bg-white" id="create_branch">
          <div class="col-1 px-1"><i class="fa fa-fw fa-sitemap"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{if $edit}{$msg_editlocation}{else}{$msg_createcontext}{/if}</div>
          <div class="col-md px-1">
            {if $edit}
            {if $move_targets}
            <select class="form-select" name="move_to" id="move_to">
              {foreach $move_targets as $tdn => $label}<option value="{$tdn|escape}"{if $tdn|lower == $edit_parent|lower} selected{/if}>{$label|escape}</option>{/foreach}
            </select>
            <div class="form-text">{$msg_movehelp}</div>
            {else}
            <input type="text" class="form-control" value="{$edit_location|escape}" readonly>
            <div class="form-text">{if $move_blocked}{$move_blocked|escape}{else}{$msg_editlocationhelp}{/if}</div>
            {/if}
            {else}
            <select class="form-select" name="branch" id="branch">
              {foreach $branches as $bdn => $label}<option value="{$bdn|escape}"{if $form.branch == $bdn} selected{/if}>{$label|escape}</option>{/foreach}
            </select>
            {/if}
          </div>
        </div>
        <div class="row align-items-center p-2" id="create_name">
          <div class="col-1 px-1"><i class="fa fa-fw fa-users"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="name">{$msg_groupname}</label></div>
          <div class="col-md px-1"><input class="form-control" name="name" id="name" value="{$form.name|escape}" {if $edit}readonly{else}required{/if}></div>
        </div>
        <div class="row align-items-center p-2 bg-white" id="create_description">
          <div class="col-1 px-1"><i class="fa fa-fw fa-info-circle"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="description">{$msg_label_description}</label></div>
          <div class="col-md px-1"><input class="form-control" name="description" id="description" value="{$form.description|escape}"></div>
        </div>
        {if $edit}
        {if $edit_gid}
        <div class="row align-items-center p-2" id="edit_posix">
          <div class="col-1 px-1"><i class="fa fa-fw fa-terminal"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_label_gidnumber}</div>
          <div class="col-md px-1"><input class="form-control" value="{$edit_gid|escape}" readonly><div class="form-text">{$msg_editlinuxloginhelp}</div></div>
        </div>
        {/if}
        <div class="row align-items-center p-2 bg-white" id="edit_members">
          <div class="col-1 px-1"><i class="fa fa-fw fa-user-group"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_editmembers}</div>
          <div class="col-md px-1"><a class="btn btn-outline-primary btn-sm" href="index.php?page=display&dn={$dn|escape:'url'}"><i class="fa fa-fw fa-user-group"></i> {$edit_membercount} </a><div class="form-text">{$msg_editmembershelp}</div></div>
        </div>
        {else}
        <div class="row align-items-center p-2" id="create_firstmember">
          <div class="col-1 px-1"><i class="fa fa-fw fa-user-plus"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="firstmember-search">{$msg_groupfirstmember}{if $placeholder_set} <span class="text-secondary">({$msg_optional})</span>{/if}</label></div>
          <div class="col-md px-1">
            <input type="hidden" name="firstmember" id="firstmember" value="{$form.firstmember|escape}">
            <input class="form-control" id="firstmember-search" placeholder="{$msg_groupaddmembersearch}" autocomplete="off" data-add="{$msg_groupaddsuggestion|escape}">
            <div class="list-group mt-1" id="firstmember-results"></div>
          </div>
        </div>
        {/if}
      </div></div>
      <div class="card-footer text-center">
        <button type="submit" class="btn btn-success m-1"><i class="fa fa-fw fa-check-square-o"></i> {if $edit}{$msg_submit}{else}{$msg_creategroup}{/if}</button>
        <a href="{if $edit}index.php?page=display&dn={$dn|escape:'url'}{else}index.php?page=searchallgroups{/if}" class="btn btn-outline-secondary m-1"><i class="fa fa-fw fa-cancel"></i> {if $edit}{$msg_cancelbacktoentry}{else}{$msg_cancel|default:'Cancel'}{/if}</a>
      </div>
      </form>
    </div>
  </div>
  <div class="col-md-2"></div>
</div>
