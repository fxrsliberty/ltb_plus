{* One form for creating and editing a person: $form_mode "create" or "edit" *}
{if $form_mode == 'edit'}{$edit=true}{$mmode='update'}{else}{$edit=false}{$mmode='create'}{/if}
<div class="{if $edit}update{else}create{/if} row">
    <div class="col-md-2"></div>
    <div class="col-md-8">
        <div class="card mb-3 shadow">
            <div class="card-header text-bg-secondary text-center">
                <p class="card-title">
                {if $edit}
                    <i class="fa fa-fw fa-pen-to-square"></i>
                    {$msg_edittitle}: {$entry.{$attributes_map.{$card_title}.attribute}.0}
                {else}
                    <i class="fa fa-fw fa-circle-plus"></i>
                    {$msg_createentry}
                {/if}
                </p>
            </div>

            <form method="post" enctype="multipart/form-data"{if $edit} action="index.php?page=update"{/if}>
            {if $edit}<input type="hidden" name="dn" value="{$dn|escape}"/><input type="hidden" name="token" value="{$form_token}"/>{/if}

            <div class="card-body">
                <div class="container-fluid">

                {if $create_types and !$edit}
                    <div class="row align-items-center p-2" id="create_type">
                        <div class="col-1 px-1"><i class="fa fa-fw fa-shapes"></i></div>
                        <div class="col-11 col-md-3 fw-semibold px-1">{$msg_createtype}</div>
                        <div class="col-md px-1">
                            <div class="btn-group" role="group">
                                <a class="btn btn-success" href="index.php?page=create"><i class="fa fa-fw fa-user"></i> {$msg_createtype_person}</a>
                                <a class="btn btn-outline-success" href="index.php?page=creategroup"><i class="fa fa-fw fa-users"></i> {$msg_createtype_group}</a>
                                {if $use_createcontext}<a class="btn btn-outline-success" href="index.php?page=createcontext"><i class="fa fa-fw fa-folder-tree"></i> {$msg_createtype_context}</a>{/if}
                            </div>
                        </div>
                    </div>
                {/if}
                {if $edit}
                    <div class="row align-items-center p-2 bg-white" id="create_branch">
                        <div class="col-1 px-1"><i class="fa fa-fw fa-sitemap"></i></div>
                        <div class="col-11 col-md-3 fw-semibold px-1">{$msg_editlocation}</div>
                        <div class="col-md px-1">
                            <input type="text" class="form-control" value="{$edit_location|escape}" readonly>
                            <div class="form-text">{$msg_editlocationhelp}</div>
                        </div>
                    </div>
                {elseif $create_branch_type == "list" or $create_branch_type == "static_list" or $create_branch_type == "contexts"}
                    <div class="row align-items-center p-2 bg-white" id="create_branch">
                        <div class="col-1 px-1">
                            <i class="fa fa-fw fa-sitemap"></i>
                        </div>
                        <div class="col-11 col-md-3 fw-semibold px-1">
                            {if $create_branch_type == "contexts"}{$msg_createcontext}{else}{$msg_createbranch}{/if}
                        </div>
                        <div class="col-md px-1">
                            <select class="form-control" name="create_branch" required>
                            {foreach $branch_list as $blvalue}
                                <option value="{$blvalue@key}"{if $blvalue@key == $create_branch_selected} selected{/if}>{$blvalue}</option>
                            {/foreach}
                            </select>
                        </div>
                    </div>
                {/if}

                {foreach from=$form_items_shown item=item name=items}
                {$attribute=$attributes_map.{$item}.attribute}
                {$type=$attributes_map.{$item}.type}
                {$faclass=$attributes_map.{$item}.faclass}
                {$multivalued=$attributes_map.{$item}.multivalued}
                {$pattern=$attributes_map.{$item}.pattern}
                {$required=0}
                {if ($attributes_map.{$item}.mandatory|is_array)}
                {if in_array('all',$attributes_map.{$item}.mandatory) or in_array($mmode,$attributes_map.{$item}.mandatory)}
                {$required=1}
                {/if}
                {/if}

                    <div class="row align-items-center p-2{if $smarty.foreach.items.iteration % 2 == 0} bg-white{/if}" id="create_{$item}">
                        <div class="col-1 px-1">
                            <i class="fa fa-fw fa-{$faclass}"></i>
                        </div>
                        <div class="col-11 col-md-3 fw-semibold px-1">
                            {$msg_label_{$item}}
                            {if $msg_tooltip_{$item}}<span data-bs-toggle="tooltip" data-bs-placement="right" data-bs-title="{$msg_tooltip_{$item}}"><i class="fa fa-fw fa-regular fa-circle-question"></i></span>{/if}
                        </div>
                        <div class="col-md px-1">
                            {if $edit and $item == 'identifier'}
                            <input type="text" class="form-control" value="{$entry.$attribute.0|escape}" readonly>
                            {elseif $edit}
                                {if !({$entry.$attribute.0})}
                                {include 'value_editor.tpl' item=$item itemindex=0 value="" type=$type list=$item_list.$item multivalued=$multivalued pattern=$pattern required=$required truncate_value_after=10000}
                                {else}
                                {foreach from=$entry.{$attribute} item=$value name=updatevalue}
                                {include 'value_editor.tpl' item=$item itemindex=$smarty.foreach.updatevalue.index multivalued=$multivalued pattern=$pattern required=$required value=$value type=$type list=$item_list.$item truncate_value_after=10000}
                                {/foreach}
                                {/if}
                            {elseif $item == 'identifier' and $create_identifier_format}
                            <input type="text" class="form-control" id="identifier-preview" data-format="{$create_identifier_format}" readonly placeholder="{$msg_identifierfrom|replace:'%f':$create_identifier_format}">
                            <div class="form-text">{$msg_identifierhelp}</div>
                            {else}
                            {include 'value_editor.tpl' item=$item itemindex=0 value="" type=$type list=$item_list.$item multivalued=$multivalued pattern=$pattern required=$required truncate_value_after=10000}
                            {/if}
                        </div>
                    </div>
                {/foreach}

                {if $edit and $edit_posix}
                    <div class="row align-items-start p-2 bg-white" id="edit_posix">
                        <div class="col-1 px-1"><i class="fa fa-fw fa-terminal"></i></div>
                        <div class="col-11 col-md-3 fw-semibold px-1">{$msg_editlinuxlogin}</div>
                        <div class="col-md px-1">
                            <div class="row g-2">
                                <div class="col-sm-6"><label class="form-label small mb-0">{$msg_label_uidnumber}</label><input class="form-control" value="{$edit_posix.uidnumber|escape}" readonly></div>
                                <div class="col-sm-6"><label class="form-label small mb-0">{$msg_label_gidnumber}</label><input class="form-control" value="{$edit_posix.gidnumber|escape}{if $edit_posix.groupname} ({$edit_posix.groupname|escape}){/if}" readonly></div>
                                <div class="col-sm-6"><label class="form-label small mb-0">{$msg_label_homedirectory}</label><input class="form-control" value="{$edit_posix.homedirectory|escape}" readonly></div>
                                <div class="col-sm-6"><label class="form-label small mb-0">{$msg_label_loginshell}</label><input class="form-control" value="{$edit_posix.loginshell|escape}" readonly></div>
                            </div>
                            <div class="form-text">{$msg_editlinuxloginhelp}</div>
                        </div>
                    </div>
                {/if}
                {if $create_photo}
                    <div class="row align-items-center p-2" id="create_photo">
                        <div class="col-1 px-1"><i class="fa fa-fw fa-camera"></i></div>
                        <div class="col-11 col-md-3 fw-semibold px-1">{$msg_label_photo}</div>
                        <div class="col-md px-1">
                            {if $edit and $edit_hasphoto}<img src="index.php?page=photo&dn={$dn|escape:'url'}&v={$smarty.now}" class="img-thumbnail mb-2 d-block" style="max-height:160px" alt="" id="photo-current">{/if}
                            <input type="file" class="form-control" name="photo" id="photo-input" accept="image/jpeg,image/png,image/webp">
                            <div class="form-text">{$msg_photohelp|replace:'%s':$photo_max_mb}{if $edit and $edit_hasphoto} {$msg_photokeep}{/if}</div>
                            {if $edit and $edit_hasphoto}<div class="form-check mt-1"><input class="form-check-input" type="checkbox" name="photo_remove" value="1" id="photo-remove"><label class="form-check-label" for="photo-remove">{$msg_photoremovecheck}</label></div>{/if}
                            <img id="photo-preview" class="img-thumbnail mt-2 d-none" style="max-height:160px" alt="">
                        </div>
                    </div>
                {/if}
                </div>

            </div>

            <div class="card-footer text-center">
                <button type="submit" class="btn btn-success m-1">
                    <i class="fa fa-fw fa-check-square-o"></i> {$msg_submit}
                </button>
                {if $edit}<a href="?page=display&dn={$dn|escape:'url'}" class="btn btn-outline-secondary m-1"><i class="fa fa-fw fa-cancel"></i> {$msg_cancelbacktoentry}</a>{/if}
            </div>

            {if !$edit}<input type="hidden" name="action" value="createentry" />{/if}
            </form>

        </div>
    </div>
    <div class="col-md-2"></div>
</div>

{if $create_identifier_format and !$edit}
<script>
// preview of the identifier the server will build (same rules; a number is added there if it is taken)
document.addEventListener("DOMContentLoaded", function () {
  var out = document.getElementById("identifier-preview"); if (!out) { return; }
  var fmt = out.dataset.format;
  var part = function (s) {
    return (s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim()
      .replace(/[\s_]+/g, "-").replace(/[^a-z0-9-]/g, "").replace(/-+/g, "-").replace(/^-|-$/g, "");
  };
  var field = function (n) { return document.querySelector('[name^="' + n + '"]'); };
  var upd = function () {
    var f = part((field("firstname") || {}).value), l = part((field("lastname") || {}).value), i = f.charAt(0);
    var m = { "first.last": f + "." + l, "f.last": i + "." + l, "firstlast": f + l, "flast": i + l, "last.first": l + "." + f, "first_last": f + "_" + l };
    out.value = (f && l) ? m[fmt] : "";
  };
  ["firstname", "lastname"].forEach(function (n) { var e = field(n); if (e) { e.addEventListener("input", upd); } });
  upd();
});
</script>
{/if}

{if $create_photo}
<script>
document.addEventListener("DOMContentLoaded", function () {
  var inp = document.getElementById("photo-input"), img = document.getElementById("photo-preview");
  if (!inp) { return; }
  inp.addEventListener("change", function () {
    if (inp.files && inp.files[0]) { img.src = URL.createObjectURL(inp.files[0]); img.classList.remove("d-none"); }
    else { img.classList.add("d-none"); }
  });
});
</script>
{/if}
