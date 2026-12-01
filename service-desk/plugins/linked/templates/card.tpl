        {if $linked_twins}
        <div class="card mb-3 shadow" id="linked-accounts">
            <div class="card-header text-center"><i class="fa fa-fw fa-link"></i> {$msg_linkedaccounts}</div>
            <div class="card-body">
            {if $linkedresult}<div class="alert {if $linkedresult == 'linkedpasswordset' or $linkedresult == 'linkedunlocked'}alert-success{else}alert-danger{/if}">{$msg_{$linkedresult}}</div>{/if}
            {foreach $linked_twins as $tw}
              <div class="border rounded p-2 mb-2">
                <div class="d-flex justify-content-between align-items-center">
                  <span><strong>{$tw.label|escape}</strong> &middot; <code>{$tw.uid|escape}</code></span>
                  <span class="badge {if $tw.state == 'open'}text-bg-success{elseif $tw.state == 'leaver'}text-bg-secondary{else}text-bg-danger{/if}">{$tw.statelabel|escape}</span>
                </div>
                {if $linked_self and $tw.state != 'leaver'}
                <form method="post" action="index.php?page=linkedaccount" class="mt-2">
                  <input type="hidden" name="dn" value="{$linked_dn|escape}"><input type="hidden" name="zone" value="{$tw.zone|escape}"><input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="setpassword">
                  <div class="input-group input-group-sm">
                    <input type="password" class="form-control" name="mainpw" placeholder="{$msg_linkedcurrentpassword}" autocomplete="current-password" required>
                    <input type="password" class="form-control" name="password" placeholder="{$msg_linkednewpassword}" autocomplete="new-password" required>
                    <input type="password" class="form-control" name="password2" placeholder="{$msg_linkedrepeatpassword}" autocomplete="new-password" required>
                    <button type="submit" class="btn btn-outline-primary"><i class="fa fa-fw fa-key"></i> {$msg_linkedsetpassword}</button>
                  </div>
                  <div class="form-text">{if $tw.haspassword}{$msg_linkedpasswordhelp}{else}{$msg_linkednopassword}{/if}</div>
                </form>
                {/if}
                {if $use_linkedunlock and $tw.state == 'failurelock'}
                <form method="post" action="index.php?page=linkedaccount" class="mt-2">
                  <input type="hidden" name="dn" value="{$linked_dn|escape}"><input type="hidden" name="zone" value="{$tw.zone|escape}"><input type="hidden" name="token" value="{$form_token}"><input type="hidden" name="action" value="unlock">
                  <div class="input-group input-group-sm"><input type="password" class="form-control form-control-sm" name="callerpw" placeholder="{$msg_linkedyourpassword}" autocomplete="current-password" required>
                  <button type="submit" class="btn btn-sm btn-outline-success"><i class="fa fa-fw fa-unlock"></i> {$msg_linkedunlock}</button></div>
                </form>
                {/if}
              </div>
            {/foreach}
            </div>
        </div>
        {/if}
