// Group page: add members through a directory search, remove them with a confirmation.
// Add-a-group form: pick the optional first member through the same directory search.
// Suggestions are green rows with an "Add" label on the right; Enter takes the first one.
function memberSuggestion(display, label) {
  return $('<button type="button" class="list-group-item list-group-item-action list-group-item-success d-flex justify-content-between align-items-center"></button>')
    .append($("<span></span>").text(display))
    .append($('<span class="badge text-bg-success"><i class="fa fa-fw fa-user-plus"></i> </span>').append(document.createTextNode(label)));
}
function enterTakesFirst($input, $results) {
  $input.on("keydown", function (ev) {
    if (ev.key !== "Enter") { return; }
    ev.preventDefault();
    $results.children("button:not(.disabled)").first().trigger("click");
  });
}
$(document).ready(function(){
  var $s = $("#firstmember-search"); if (!$s.length) { return; }
  var timer;
  $s.on("input", function () {
    var q = $(this).val(); $("#firstmember").val("");
    clearTimeout(timer);
    if (q.length < 2) { $("#firstmember-results").empty(); return; }
    timer = setTimeout(function () {
      $.post("index.php", { 'apiendpoint': 'search_dn', 'search': q, 'search_type': 'dn_link' }, function (data) {
        var $r = $("#firstmember-results").empty();
        (data.entries || []).forEach(function (e) {
          var $a = memberSuggestion(e.display, $s.data("add") || "Add");
          $a.on("click", function () { $("#firstmember").val(e.dn); $s.val(e.display); $r.empty(); });
          $r.append($a);
        });
      }, 'json');
    }, 300);
  });
  enterTakesFirst($s, $("#firstmember-results"));
});

$(document).ready(function(){
  var groupdn = $("div#group-dn").data("group-dn");
  if (!groupdn) { return; }
  var timer;

  function showToast(label) {
    var $toast = $($("#toast-template").html());
    $toast.find('.toast-body > span').hide();
    $toast.find('[data-label='+label+']').show();
    $(".toast-container").append($toast);
    var t = new bootstrap.Toast($toast[0]);
    $toast.on('hidden.bs.toast', function () { $(this).remove(); });
    t.show();
  }

  function update(memberdn, checked, done) {
    $.post("index.php", { 'apiendpoint': 'update_group_membership', 'userdn': memberdn, 'dn': groupdn, 'checked': checked }, function (data) {
      if (data.error) { showToast(checked ? 'group-added-ko' : 'group-removed-ko'); }
      else { showToast(checked ? 'group-added-ok' : 'group-removed-ok'); setTimeout(function(){ location.reload(); }, 600); }
      if (done) { done(); }
    }, 'json');
  }

  $("#group-member-search").on("input", function () {
    var q = $(this).val();
    clearTimeout(timer);
    if (q.length < 2) { $("#group-member-results").empty(); return; }
    timer = setTimeout(function () {
      $.post("index.php", { 'apiendpoint': 'search_dn', 'search': q, 'search_type': 'dn_link' }, function (data) {
        var $r = $("#group-member-results").empty();
        var present = {};
        $("button.group-member-remove, td a").each(function(){ var d = $(this).data("member-dn"); if (d) { present[String(d).toLowerCase()] = 1; } });
        (data.entries || []).forEach(function (e) {
          var $a = memberSuggestion(e.display, $("#group-member-search").data("add") || "Add");
          if (present[e.dn.toLowerCase()]) { $a.addClass("disabled").removeClass("list-group-item-success").find(".badge").replaceWith('<i class="fa fa-fw fa-check"></i>'); }
          else { $a.on("click", function () { $(this).addClass("disabled"); update(e.dn, true); }); }
          $r.append($a);
        });
        if (data.warning) { $r.append($('<div class="list-group-item text-warning"></div>').text(data.warning)); }
      }, 'json');
    }, 300);
  });

  enterTakesFirst($("#group-member-search"), $("#group-member-results"));

  $(document).on("click", "button.group-member-remove", function () {
    var $b = $(this);
    if (!confirm($b.data("member-name") + " ?")) { return; }
    $b.prop("disabled", true);
    update($b.data("member-dn"), false, function(){ $b.prop("disabled", false); });
  });
});
