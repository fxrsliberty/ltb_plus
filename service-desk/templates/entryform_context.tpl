{* One form for creating and editing a container: $form_mode "create" or "edit" (same layout as the person form) *}
{if $form_mode == 'edit'}{$edit=true}{else}{$edit=false}{/if}
<div class="{if $edit}update{else}create{/if} row">
  <div class="col-md-2"></div>
  <div class="col-md-8">
    {if $contextresult}<div class="alert {if $contextresult == 'contextcreateok' or $contextresult == 'contextupdateok' or $contextresult == 'contextmoved'}alert-success{else}alert-danger{/if}"><i class="fa fa-fw fa-folder-tree"></i> {$msg_{$contextresult}}{if $contextresult == 'contextcreateok' and $created_label}: {$created_label|escape}{/if}
      {if $contextresult == 'contextcreateok' and $created_dn and $use_directorytree}<a class="btn btn-sm btn-outline-success ms-2" id="show-in-tree" href="index.php?page=directorytree&dn={$created_dn|escape:'url'}"><i class="fa fa-fw fa-sitemap"></i> {$msg_treeshow}</a>{/if}</div>{/if}
    <div class="card mb-3 shadow">
      <div class="card-header text-bg-secondary text-center">
        <p class="card-title">{if $edit}<i class="fa fa-fw fa-pen-to-square"></i> {$msg_editcontext}: {$form.name|escape}{else}<i class="fa fa-fw fa-circle-plus"></i> {$msg_createentry}{/if}</p>
      </div>
      <form method="post" action="index.php?page={if $edit}updatecontext{else}createcontext{/if}">
      <input type="hidden" name="action" value="{if $edit}updatecontext{else}createcontext{/if}">
      {if $edit}<input type="hidden" name="dn" value="{$dn|escape}"><input type="hidden" name="token" value="{$form_token}">{/if}
      <div class="card-body"><div class="container-fluid">
        {if !$edit}
        <div class="row align-items-center p-2" id="create_type">
          <div class="col-1 px-1"><i class="fa fa-fw fa-shapes"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_createtype}</div>
          <div class="col-md px-1"><div class="btn-group" role="group">
            <a class="btn btn-outline-success" href="index.php?page=create"><i class="fa fa-fw fa-user"></i> {$msg_createtype_person}</a>
            <a class="btn btn-outline-success" href="index.php?page=creategroup"><i class="fa fa-fw fa-users"></i> {$msg_createtype_group}</a>
            <a class="btn btn-success" href="index.php?page=createcontext"><i class="fa fa-fw fa-folder-tree"></i> {$msg_createtype_context}</a>
          </div></div>
        </div>
        {/if}
        {if $edit}
        <div class="row align-items-center p-2" id="create_type">
          <div class="col-1 px-1"><i class="fa fa-fw fa-shapes"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_addinside}</div>
          <div class="col-md px-1">
            <div class="btn-group" role="group">
              {if $add_person}<a class="btn btn-outline-success" id="add-person" href="index.php?page=create&context={$dn|escape:'url'}"><i class="fa fa-fw fa-user"></i> {$msg_createtype_person}</a>{/if}
              {if $add_group}<a class="btn btn-outline-success" id="add-group" href="index.php?page=creategroup&branch={$dn|escape:'url'}"><i class="fa fa-fw fa-users"></i> {$msg_createtype_group}</a>{/if}
              {if $add_container}<a class="btn btn-outline-success" id="add-container" href="index.php?page=createcontext&parent={$dn|escape:'url'}"><i class="fa fa-fw fa-folder-tree"></i> {$msg_createtype_context}</a>{/if}
            </div>
            <div class="form-text">{$msg_addinsidehelp}</div>
          </div>
        </div>
        <div class="row align-items-center p-2" id="edit_holds">
          <div class="col-1 px-1"><i class="fa fa-fw fa-list"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{$msg_holds}</div>
          <div class="col-md px-1">{$holds.people} {$msg_holdspeople} &middot; {$holds.groups} {$msg_holdsgroups} &middot; {$holds.containers} {$msg_holdscontainers}</div>
        </div>
        {/if}
        <div class="row align-items-center p-2 bg-white" id="create_branch">
          <div class="col-1 px-1"><i class="fa fa-fw fa-sitemap"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1">{if $edit}{$msg_editlocation}{else}<label for="parent">{$msg_contextparent}</label>{/if}</div>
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
            <select class="form-select" name="parent" id="parent" onchange="document.getElementById('create_holds').classList.toggle('d-none', this.value !== this.dataset.root)" data-root="{$root_dn|escape}">
              {foreach $parents as $pdn => $label}<option value="{$pdn|escape}"{if $form.parent == $pdn} selected{/if}>{$label|escape}</option>{/foreach}
            </select>
            {/if}
          </div>
        </div>
        {if !$edit}
        <div class="row align-items-center p-2{if $form.parent != $root_dn} d-none{/if}" id="create_holds">
          <div class="col-1 px-1"><i class="fa fa-fw fa-shapes"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="holds">{$msg_contextholds}</label></div>
          <div class="col-md px-1">
            <select class="form-select" name="holds" id="holds">
              <option value="people"{if $form.holds == 'people'} selected{/if}>{$msg_contextholdspeople}</option>
              <option value="groups"{if $form.holds == 'groups'} selected{/if}>{$msg_contextholdsgroups}</option>
            </select>
            <div class="form-text">{$msg_contextholdshelp}</div>
          </div>
        </div>
        {/if}
        <div class="row align-items-center p-2" id="create_name">
          <div class="col-1 px-1"><i class="fa fa-fw fa-folder"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="name">{$msg_contextname}</label></div>
          <div class="col-md px-1"><input class="form-control" name="name" id="name" value="{$form.name|escape}" {if $edit}readonly{else}required{/if}></div>
        </div>
        <div class="row align-items-center p-2 bg-white" id="create_description">
          <div class="col-1 px-1"><i class="fa fa-fw fa-info-circle"></i></div>
          <div class="col-11 col-md-3 fw-semibold px-1"><label for="description">{$msg_label_description}</label></div>
          <div class="col-md px-1"><input class="form-control" name="description" id="description" value="{$form.description|escape}">{if !$edit}<div class="form-text">{$msg_contexthelp}</div>{/if}</div>
        </div>
      </div></div>
      <div class="card-footer text-center">
        <button type="submit" class="btn btn-success m-1"><i class="fa fa-fw fa-check-square-o"></i> {if $edit}{$msg_submit}{else}{$msg_createcontextbutton}{/if}</button>
        {if $edit}{if $use_directorytree}<a class="btn btn-outline-secondary m-1" id="show-in-tree" href="index.php?page=directorytree&dn={$dn|escape:'url'}"><i class="fa fa-fw fa-sitemap"></i> {$msg_treeshow}</a>{/if}<a href="index.php?page=directorytree&dn={$dn|escape:'url'}" class="btn btn-outline-secondary m-1"><i class="fa fa-fw fa-cancel"></i> {$msg_cancel|default:'Cancel'}</a>{/if}
      </div>
      </form>
    </div>
  </div>
  <div class="col-md-2"></div>
</div>
