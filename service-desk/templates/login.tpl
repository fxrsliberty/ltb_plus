<div class="row m-5 p-3">
<div class="col-md-6">
  <img src="{$logo}" alt="{$msg_title}" class="logo img-fluid mx-auto d-block" />
</div>
<div class="col-md-6 p-5">

  {if $sso_not_allowed}
  <div class="alert alert-warning"><i class="fa fa-fw fa-user-lock"></i> {$msg_ssonotallowed|replace:'%s':$sso_login|escape}</div>
  <div class="d-grid gap-2">
    <a class="btn btn-outline-primary" href="/password/"><i class="fa fa-fw fa-key"></i> {$msg_ssochangepassword}</a>
    <a class="btn btn-outline-primary" href="/directory/"><i class="fa fa-fw fa-address-book"></i> {$msg_ssowhitepages}</a>
    <a class="btn btn-outline-secondary" href="/"><i class="fa fa-fw fa-house"></i> LDAP ToolBox</a>
    {if $logout_link}<a class="btn btn-outline-secondary" href="{$logout_link}"><i class="fa fa-fw fa-sign-out"></i> {$msg_ssosignout}</a>{/if}
  </div>
  {else}
  <div class="alert alert-success">{$msg_authenticate|unescape: "html" nofilter}</div>

  <form method="post" action="index.php?page=login">

  <div class="mb-3">
    <label for="inputLogin" class="form-label">{$msg_login}</label>
    <div class="input-group">
      <span class="input-group-text"><i class="fa fa-user"></i></span>
      <input type="text" class="form-control" id="inputLogin" name="login" required />
    </div>
  </div>
  <div class="mb-3">
    <label for="inputPassword" class="form-label">{$msg_password}</label>
    <div class="input-group">
      <span class="input-group-text"><i class="fa fa-lock"></i></span>
      <input type="password" class="form-control" id="inputPassword" name="password" required />
    </div>
  </div>

  <input type="hidden" name="return_page" value="{$return_page|escape}" />
  <input type="hidden" name="return_dn" value="{$return_dn|escape}" />
  <input type="hidden" name="return_search" value="{$return_search|escape}" />
  <input type="hidden" name="action" value="login" />

  <div class="text-center">
    <button type="submit" class="btn btn-success" >
      {$msg_login}
    </button>
  </div>

  </form>
  {/if}

</div>
</div>
