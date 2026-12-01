{* Settings > Linked accounts (linked accounts plugin) *}
{if $zoneresult}
<div class="alert {if $zoneresult == 'linkedzoneadded' or $zoneresult == 'linkedzoneremoved' or $zoneresult == 'linkedzonesynced'}alert-success{elseif $zoneresult == 'linkedzoneadopt'}alert-warning{else}alert-danger{/if}" id="zoneresult" data-result="{$zoneresult}">
  <i class="fa fa-fw fa-info-circle"></i> {$msg_{$zoneresult}|default:$zoneresult}
  {if $zonelines}<details class="mt-2"{if $zonepending} open{/if}><summary>{$msg_linkedzonedetails}</summary><ul class="mb-0">{foreach $zonelines as $l}{if $l|strstr:"WARNING" === $l}<li class="text-danger fw-bold zone-warning">{$l}</li>{else}<li><code>{$l}</code></li>{/if}{/foreach}</ul></details>{/if}
  {if $zonepending}
  <form method="post" action="index.php?page=linkedzones" class="mt-2" id="zone-adopt">
    <input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="adopt">
    <div class="input-group input-group-sm"><input type="password" class="form-control form-control-sm" name="callerpw" placeholder="{$msg_linkedyourpassword}" autocomplete="current-password" required><button type="submit" class="btn btn-warning btn-sm"><i class="fa fa-fw fa-check"></i> {$msg_linkedzoneadoptconfirm} ({$zonepending})</button></div>
  </form>
  {/if}
</div>
{/if}
<p class="text-muted">{$msg_linkedzoneshelp}</p>
<div class="card mb-3" id="linked-zones">
  <div class="card-header"><i class="fa fa-fw fa-link"></i> {$msg_linkedzones}</div>
  {if $linked_zones}
  <div class="table-responsive"><table class="table table-sm mb-0 align-middle">
    <thead><tr><th>{$msg_linkedzonename_label}</th><th>{$msg_linkedzonesource_label}</th><th>{$msg_linkedzonesuffix_label}</th><th>{$msg_linkedzoneplace_label}</th><th>{$msg_linkedzonetwins}</th><th></th></tr></thead>
    <tbody>
    {foreach $linked_zones as $z}
      <tr class="linked-zone" data-zone="{$z.name}">
        <td><strong>{$z.label}</strong> <span class="text-muted">({$z.name})</span></td>
        <td>{$z.sourcelabel}</td>
        <td><code>{$z.suffix}</code></td>
        <td><small><code>{$z.branch}</code><br><code>{$z.group}</code><br>+{$z.uid_offset}</small></td>
        <td><span class="badge text-bg-success">{$z.open}</span> <span class="badge text-bg-secondary">{$z.closed}</span></td>
        <td>
          <form method="post" action="index.php?page=linkedzones" onsubmit="return confirm('{$msg_linkedzoneremoveconfirm|escape:'javascript'}');">
            <input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="remove"><input type="hidden" name="name" value="{$z.name}">
            <div class="input-group input-group-sm"><input type="password" class="form-control form-control-sm" name="callerpw" placeholder="{$msg_linkedyourpassword}" autocomplete="current-password" required>
            <button type="submit" class="btn btn-sm btn-outline-danger"><i class="fa fa-fw fa-trash"></i> {$msg_linkedzoneremove}</button></div>
          </form>
        </td>
      </tr>
    {/foreach}
    </tbody>
  </table></div>
  <div class="card-body pt-2">
    <form method="post" action="index.php?page=linkedzones"><input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="sync">
      <div class="input-group input-group-sm w-auto"><input type="password" class="form-control form-control-sm" name="callerpw" placeholder="{$msg_linkedyourpassword}" autocomplete="current-password" required><button type="submit" class="btn btn-sm btn-outline-secondary"><i class="fa fa-fw fa-sync"></i> {$msg_linkedzonesync}</button></div></form>
  </div>
  {else}
  <div class="card-body text-muted">{$msg_linkedzonesnone}</div>
  {/if}
</div>

<div class="card mb-3" id="linked-zone-add">
  <div class="card-header"><i class="fa fa-fw fa-plus"></i> {$msg_linkedzoneadd}</div>
  <div class="card-body">
  <form method="post" action="index.php?page=linkedzones">
    <input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="add">
    <div class="row g-2">
      <div class="col-md-3"><label class="form-label" for="lz_name">{$msg_linkedzonename_label}</label>
        <input class="form-control" id="lz_name" name="name" required pattern="[a-z0-9][a-z0-9-]*" maxlength="31"><div class="form-text">{$msg_linkedzonename_help}</div></div>
      <div class="col-md-3"><label class="form-label" for="lz_label">{$msg_linkedzonelabel_label}</label>
        <input class="form-control" id="lz_label" name="label" maxlength="40"></div>
      <div class="col-md-3"><label class="form-label" for="lz_suffix">{$msg_linkedzonesuffix_label}</label>
        <input class="form-control" id="lz_suffix" name="suffix" required pattern="\.[a-z0-9][a-z0-9._-]*" maxlength="32" placeholder=".adm"><div class="form-text">{$msg_linkedzonesuffix_help}</div></div>
      <div class="col-md-3"><label class="form-label" for="lz_offset">{$msg_linkedzoneoffset_label}</label>
        <input class="form-control" id="lz_offset" name="uid_offset" type="number" min="1" value="{$linked_next_offset}"><div class="form-text">{$msg_linkedzoneoffset_help}</div></div>
      <div class="col-12"><label class="form-label" for="lz_source">{$msg_linkedzonesource_label}</label>
        <select class="form-select" id="lz_source" name="source" required>
          <option value="" selected disabled>{$msg_linkedzonechoose}</option>
          {foreach $linked_groups as $gdn => $glabel}<option value="{$gdn}">{$glabel}</option>{/foreach}
        </select></div>
      <div class="col-12">
        <div class="form-check"><input class="form-check-input" type="radio" name="place" id="lz_place_d" value="default" required><label class="form-check-label" for="lz_place_d">{$msg_linkedzoneplace_default}</label></div>
        <div class="form-check"><input class="form-check-input" type="radio" name="place" id="lz_place_o" value="other"><label class="form-check-label" for="lz_place_o">{$msg_linkedzoneplace_other}</label></div>
      </div>
      <div class="col-md-6"><label class="form-label" for="lz_branch">{$msg_linkedzonebranch_label}</label><input class="form-control" id="lz_branch" name="branch" oninput="document.getElementById('lz_place_o').checked = true"></div>
      <div class="col-md-6"><label class="form-label" for="lz_group">{$msg_linkedzonegroup_label}</label><input class="form-control" id="lz_group" name="group" oninput="document.getElementById('lz_place_o').checked = true"></div>
    </div>
    <div class="col-md-6 mt-3 px-0"><label class="form-label" for="lz_callerpw">{$msg_linkedyourpassword}</label>
      <input type="password" class="form-control" id="lz_callerpw" name="callerpw" autocomplete="current-password" required>
      <div class="form-text">{$msg_linkedyourpasswordhelp}</div></div>
    <button type="submit" class="btn btn-primary mt-3"><i class="fa fa-fw fa-plus"></i> {$msg_linkedzoneadd}</button>
  </form>
  </div>
</div>
