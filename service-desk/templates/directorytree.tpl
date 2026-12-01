{if $tree_result}<div class="alert {if $tree_result_ok}alert-success{else}alert-danger{/if}" id="tree-result"><i class="fa fa-fw {if $tree_result_ok}fa-check{else}fa-exclamation-circle{/if}"></i> {$tree_result|escape}</div>{/if}
<div class="row" id="directory-tree-page" data-base="{$tree_base|escape}" data-open="{$tree_open|escape}">
  <div class="col-lg-5 mb-3">
    <div class="card h-100"><div class="card-header"><i class="fa fa-fw fa-sitemap"></i> {$msg_treetitle}</div>
      <div class="card-body p-2" style="max-height:70vh;overflow:auto"><ul class="list-unstyled mb-0" id="tree-root"></ul></div>
    </div>
  </div>
  <div class="col-lg-7 mb-3">
    <div class="card h-100"><div class="card-header" id="tree-entry-title"><i class="fa fa-fw fa-info-circle"></i> {$msg_treeselect}</div>
      <div class="card-body p-2" id="tree-entry"><p class="text-secondary m-2">{$msg_treehelp}</p></div>
    </div>
  </div>
</div>
<div class="d-none" id="tree-msgs" data-set="{$msg_treepwset|escape}" data-binary="{$msg_treebinary|escape}" data-open="{$msg_treeopen|escape}" data-edit="{$msg_edittitle|escape}" data-delete="{$msg_treedelete|escape}" data-deleteconfirm="{$msg_treedeleteconfirm|escape}"></div>
