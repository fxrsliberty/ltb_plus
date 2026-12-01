{if $settingsresult}<div class="alert {if $settingsresult == 'settingssaved'}alert-success{elseif $settingsresult == 'settingsunchanged'}alert-info{else}alert-danger{/if}"><i class="fa fa-fw fa-info-circle"></i> {$msg_{$settingsresult}}</div>{/if}
{if !$settings_writable}<div class="alert alert-warning"><i class="fa fa-fw fa-exclamation-triangle"></i> {$msg_settingsreadonly}</div>{/if}
<form method="post" action="index.php?page=settings">
  <input type="hidden" name="token" value="{$settings_token}">
  <div class="row">
  {foreach $settings_sections as $section => $items}
    <div class="col-lg-6 mb-3">
      <div class="card h-100"><div class="card-header"><i class="fa fa-fw fa-sliders-h"></i> {$msg_settings_{$section}}</div>
      <ul class="list-group list-group-flush">
      {foreach $settings_choice_sections.$section|default:[] as $choice}
        <li class="list-group-item">
          <label class="form-label mb-1" for="c_{$choice.key}">{$msg_setting_{$choice.key}}</label>
          {if $choice.stored}<span class="badge text-bg-light border ms-1" title="{$msg_settingschangedhere}"><i class="fa fa-fw fa-pen"></i></span>{/if}
          <select class="form-select" id="c_{$choice.key}" name="c[{$choice.key}]">
          {foreach $choice.values as $v}
            <option value="{$v}"{if $v == $choice.value} selected{/if}>{$choice.labels.$v|escape}</option>
          {/foreach}
          </select>
        </li>
      {/foreach}
      {foreach $items as $item}
        <li class="list-group-item">
          <div class="d-flex align-items-center gap-2">
            <div class="form-check form-switch mb-0 flex-grow-1">
              <input class="form-check-input" type="checkbox" role="switch" id="s_{$item.key}" name="s[{$item.key}]" value="1"{if $item.on} checked{/if}>
              <label class="form-check-label" for="s_{$item.key}">{$msg_setting_{$item.key}|default:$item.key}</label>
              {if $item.stored}<span class="badge text-bg-light border ms-1" title="{$msg_settingschangedhere}"><i class="fa fa-fw fa-pen"></i></span>{/if}
            </div>
            {if !$item.option}
            <select class="form-select form-select-sm w-auto" name="r[{$item.key}]" aria-label="{$msg_settingswho}" title="{$msg_settingswho}">
              <option value="all"{if $item.who != 'admin'} selected{/if}>{$msg_roleall}</option>
              <option value="admin"{if $item.who == 'admin'} selected{/if}>{$msg_roleadmin}</option>
            </select>
            {/if}
          </div>
        </li>
      {/foreach}
      </ul></div>
    </div>
  {/foreach}
  </div>
  <div class="text-center">
    <button type="submit" class="btn btn-success"><i class="fa fa-fw fa-save"></i> {$msg_settingssave}</button>
    <button type="submit" name="action" value="reset" class="btn btn-outline-secondary" onclick="return confirm('{$msg_settingsresetconfirm|escape:'javascript'}');"><i class="fa fa-fw fa-undo"></i> {$msg_settingsreset}</button>
  </div>
</form>
{if $settings_links}
<div class="card mb-3" id="settings-more"><div class="card-header"><i class="fa fa-fw fa-sliders-h"></i> {$msg_settingsmore}</div>
  <div class="list-group list-group-flush">
  {foreach $settings_links as $l}<a class="list-group-item list-group-item-action" href="{$l.url}"><i class="fa fa-fw {$l.icon}"></i> {$msg_{$l.label}|default:$l.label}</a>{/foreach}
  </div>
</div>
{/if}
