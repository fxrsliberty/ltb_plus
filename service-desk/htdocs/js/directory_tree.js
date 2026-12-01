// Directory Tree: lazy tree on the left, attributes of the selected entry on the right (read only).
$(document).ready(function () {
  var page = $("#directory-tree-page"); if (!page.length) { return; }
  var msgs = $("#tree-msgs");
  var icons = { container: "fa-folder", group: "fa-users", person: "fa-user", policy: "fa-shield-halved", other: "fa-file" };
  function api(data, done) { $.post("index.php", $.extend({ apiendpoint: "directory_tree" }, data), done, "json"); }
  function node(e) {
    var li = $('<li class="my-1"></li>').attr("data-dn", e.dn);
    var tog = $('<span class="me-1" role="button" style="display:inline-block;width:1.2em"></span>');
    if (e.children) { tog.html('<i class="fa fa-fw fa-caret-right"></i>').attr("title", "expand"); }
    var lab = $('<a href="#" class="text-decoration-none"></a>').append($('<i class="fa fa-fw"></i>').addClass(icons[e.kind] || icons.other)).append(" ").append($("<span></span>").text(e.label));
    li.append(tog).append(lab);
    if (e.children) { li.append('<ul class="list-unstyled ms-3 d-none"></ul>'); }
    tog.on("click", function () { toggle(li); });
    lab.on("click", function (ev) { ev.preventDefault(); select(li, e.dn); if (e.children && li.children("ul").hasClass("d-none")) { toggle(li); } });
    return li;
  }
  function load(ul, dn, done) {
    ul.html('<li class="text-secondary"><i class="fa fa-fw fa-spinner fa-spin"></i></li>');
    api({ op: "children", dn: dn }, function (d) {
      ul.empty(); (d.entries || []).forEach(function (e) { ul.append(node(e)); });
      if (!d.entries || !d.entries.length) { ul.append('<li class="text-secondary small">-</li>'); }
      if (done) { done(); }
    });
  }
  function toggle(li, done) {
    var ul = li.children("ul"); var icon = li.children("span").find("i");
    if (ul.hasClass("d-none")) { ul.removeClass("d-none"); icon.removeClass("fa-caret-right").addClass("fa-caret-down"); if (!ul.data("loaded")) { ul.data("loaded", 1); load(ul, li.data("dn"), done); } else if (done) { done(); } }
    else { ul.addClass("d-none"); icon.removeClass("fa-caret-down").addClass("fa-caret-right"); if (done) { done(); } }
  }
  // DN compared without case or spaces around commas
  function norm(dn) { return String(dn || "").replace(/\s*,\s*/g, ",").toLowerCase(); }
  function child(ul, dn) { return ul.children("li").filter(function () { return norm($(this).data("dn")) === norm(dn); }).first(); }
  // open the tree at an entry: expand each container from the base down, then select the entry
  function openAt(root, base, target) {
    var parts = String(target).split(/(?<!\\),/), nb = String(base).split(/(?<!\\),/).length, chain = [];
    for (var i = parts.length - nb - 1; i >= 0; i--) { chain.push(parts.slice(i).join(",")); }
    var step = function (li, k) {
      if (k >= chain.length) { select(li, li.data("dn")); li[0].scrollIntoView({ block: "center" }); return; }
      var go = function () { var next = child(li.children("ul"), chain[k]); if (next.length) { step(next, k + 1); } else { select(li, li.data("dn")); } };
      if (li.children("ul").hasClass("d-none")) { toggle(li, go); } else { go(); }
    };
    step(root, 0);
  }
  function select(li, dn) {
    $("#tree-root a.fw-bold").removeClass("fw-bold");
    li.children("a").addClass("fw-bold");
    $("#tree-entry").html('<i class="fa fa-fw fa-spinner fa-spin"></i>');
    api({ op: "entry", dn: dn }, function (d) {
      if (d.error) { $("#tree-entry").text(d.error); return; }
      var title = $("#tree-entry-title").empty().append($('<i class="fa fa-fw"></i>').addClass(icons[d.kind] || icons.other)).append(" ").append($("<code></code>").text(d.dn));
      if (d.link && d.link !== d.edit) { title.append(" ").append($('<a class="btn btn-sm btn-outline-primary ms-2"></a>').attr("href", d.link).html('<i class="fa fa-fw fa-arrow-up-right-from-square"></i> ' + msgs.data("open"))); }
      if (d.edit) { title.append(" ").append($('<a class="btn btn-sm btn-outline-success ms-2" id="tree-edit"></a>').attr("href", d.edit).html('<i class="fa fa-fw fa-pen-to-square"></i> ' + msgs.data("edit"))); }
      if (d["delete"]) {
        // Delete posts to the feature's own page, which checks everything again and comes back here
        var del = $('<button type="button" class="btn btn-sm btn-outline-danger ms-2" id="tree-delete"></button>').html('<i class="fa fa-fw fa-trash"></i> ' + msgs.data("delete"));
        if (d.deletenote) { del.prop("disabled", true).attr("title", d.deletenote); title.append(" ").append($('<span class="d-inline-block" tabindex="0"></span>').attr("title", d.deletenote).append(del)); }
        else {
          del.on("click", function () {
            if (!window.confirm(msgs.data("deleteconfirm").replace("%s", d.dn))) { return; }
            var f = $('<form method="post" class="d-none"></form>').attr("action", "index.php?page=" + d["delete"]);
            f.append($('<input type="hidden" name="dn">').val(d.dn)).append($('<input type="hidden" name="returnto" value="directorytree">'));
            $("body").append(f); f.trigger("submit");
          });
          title.append(" ").append(del);
        }
      }
      var t = $('<table class="table table-sm table-striped mb-0"><tbody></tbody></table>');
      d.attributes.forEach(function (a) {
        var td = $("<td></td>");
        if (a.note === "set") { td.append($('<span class="text-secondary fst-italic"></span>').text(msgs.data("set"))); }
        else if (a.note.indexOf("binary:") === 0) { td.append($('<span class="text-secondary fst-italic"></span>').text(msgs.data("binary") + " (" + a.note.slice(7) + " bytes)")); }
        else { a.values.forEach(function (v, i) { if (i) { td.append("<br>"); } td.append($("<span></span>").text(v)); }); }
        t.find("tbody").append($("<tr></tr>").append($('<th class="text-nowrap small" style="width:30%"></th>').text(a.name)).append(td));
      });
      $("#tree-entry").empty().append(t);
    });
  }
  var base = page.data("base");
  var root = node({ dn: base, label: base, kind: "container", children: true });
  $("#tree-root").append(root);
  var want = page.data("open");
  if (want && norm(want) !== norm(base) && norm(want).endsWith("," + norm(base))) { openAt(root, base, want); }
  else { toggle(root); select(root, base); }
});
