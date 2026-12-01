{if isset($groupresult) and $groupresult}<div class="alert alert-success"><i class="fa fa-fw fa-info-circle"></i> {$msg_{$groupresult}}</div>{/if}
<div id="entriesCount" class="alert alert-success">
</div>

<div id="size_limit_reached" class="alert alert-warning"><i class="fa fa-fw fa-exclamation-triangle"></i></div>

<table id="search-listing" class="table table-striped table-hover table-condensed dataTable">
    <thead>
        <tr>
            <th class="hidden-print" data-dt-order="disable">&nbsp;</th>
            {foreach $listing_columns as $item}<th{if $attributes_map.{$item}.dtorder} data-dt-order="{$attributes_map.{$item}.dtorder}"{/if}>{$msg_label_{$item}}</th>{/foreach}
        </tr>
    </thead>
    <tbody>
    </tbody>
</table>

{if isset($search_everywhere) and $search_everywhere}
<div class="card mt-4" id="search-groups"><div class="card-header"><i class="fa fa-fw fa-users"></i> {$msg_searchgroups} <span class="badge text-bg-secondary">{$search_groups|@count}</span></div>
  <ul class="list-group list-group-flush">
  {foreach $search_groups as $g}
    <li class="list-group-item d-flex justify-content-between align-items-center">
      <span>{if $use_groupmanagement}<a href="index.php?page=display&dn={$g.dn|escape:'url'}">{$g.name|escape}</a>{else}{$g.name|escape}{/if} <small class="text-secondary">{$g.location|escape}{if $g.description} &middot; {$g.description|escape}{/if}</small></span>
      {if $use_directorytree}<a class="btn btn-sm btn-outline-secondary" href="index.php?page=directorytree&dn={$g.dn|escape:'url'}"><i class="fa fa-fw fa-sitemap"></i> {$msg_treeshow}</a>{/if}
    </li>
  {foreachelse}<li class="list-group-item text-secondary fst-italic">{$msg_searchnone}</li>{/foreach}
  </ul></div>
<div class="card mt-3" id="search-containers"><div class="card-header"><i class="fa fa-fw fa-folder"></i> {$msg_searchcontainers} <span class="badge text-bg-secondary">{$search_containers|@count}</span></div>
  <ul class="list-group list-group-flush">
  {foreach $search_containers as $c}
    <li class="list-group-item d-flex justify-content-between align-items-center">
      <span>{if $use_createcontext}<a href="index.php?page=updatecontext&dn={$c.dn|escape:'url'}">{$c.name|escape}</a>{else}{$c.name|escape}{/if} <small class="text-secondary">{$c.location|escape}{if $c.description} &middot; {$c.description|escape}{/if}</small></span>
      {if $use_directorytree}<a class="btn btn-sm btn-outline-secondary" href="index.php?page=directorytree&dn={$c.dn|escape:'url'}"><i class="fa fa-fw fa-sitemap"></i> {$msg_treeshow}</a>{/if}
    </li>
  {foreachelse}<li class="list-group-item text-secondary fst-italic">{$msg_searchnone}</li>{/foreach}
  </ul></div>
{/if}
