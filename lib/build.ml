(* Turn-key site build from a declarative {!Config}: assemble a whole odoc HTML
   tree into the themed Ocsigen site, with the shared menu, the generated
   left-navigation (from the config, replacing menu.wiki) and cross-reference
   resolution — the OCaml replacement for a project's build.sh. *)

open Util

(* an href/path is "external" — emitted verbatim — when absolute ([/…]) or a URL;
   otherwise it is relative (resolved against the per-page [{{base}}], and shipped
   into the build when it names a local asset). *)
let is_external p = (String.length p > 0 && p.[0] = '/') || is_url p

(* "https://host" from "https://host/path…" (the site origin of a URL) *)
let origin_of url =
  match Str.search_forward (Str.regexp "://") url 0 with
  | exception Not_found -> None
  | i -> (
    match String.index_from_opt url (i + 3) '/' with
    | Some j -> Some (String.sub url 0 j)
    | None -> Some url)

(* the shared menu is given either as a local file or an http(s) URL (the single
   canonical copy lives in ocsigen.github.io); fetch the URL with curl. *)
let read_menu m =
  if not (is_url m)
  then read_file m
  else
    let tmp = Filename.temp_file "wodoc-menu" ".html" in
    let rc =
      Sys.command
        (Printf.sprintf "curl -fsSL %s -o %s" (Filename.quote m)
           (Filename.quote tmp))
    in
    if rc <> 0
    then (
      Sys.remove tmp;
      failwith ("wodoc build: cannot fetch menu " ^ m));
    let s = read_file tmp in
    Sys.remove tmp; s

(* relative .html files under [root]/[sub], as "sub/...": odoc's page tree *)
let html_files root sub =
  let acc = ref [] in
  let rec walk rel =
    let abs = Filename.concat root rel in
    if Sys.is_directory abs
    then Array.iter (fun e -> walk (Filename.concat rel e)) (Sys.readdir abs)
    else if Filename.check_suffix rel ".html"
    then acc := rel :: !acc
  in
  if Sys.file_exists (Filename.concat root sub) then walk sub;
  List.sort compare !acc

(* "." / ".." / "../.." … : relative path from a page at depth [d] to the root *)
let base_of rel =
  let d = String.fold_left (fun n c -> if c = '/' then n + 1 else n) 0 rel in
  if d = 0
  then "."
  else String.concat "/" (List.init d (fun _ -> "..")) |> fun s -> s

let replace_hole template key value =
  Str.global_replace (Str.regexp_string ("{{" ^ key ^ "}}")) value template

let esc = Resolve.html_escape

(* The default highlight starter wodoc ships. It teaches odoc's bundled
   highlight.js the OCaml syntax extensions used across the Ocsigen projects, so
   ANY project's manual can show eliom, lwt or js_of_ocaml code with the right
   colours — no per-project file needed. A project with yet another syntax can
   still override the whole starter via (highlight <file>) in its config. *)
let default_highlight =
  {hl|// wodoc default syntax-highlight starter: start odoc's bundled highlight.js and
// teach it the OCaml extensions used across Ocsigen, so any doc can colour them:
//   - eliom:       let%client / %server / %shared / %rpc (per-side colour), ~%x injection
//   - lwt:         let%lwt / match%lwt / … and the let* / and* / let+ operators
//   - js_of_ocaml: object%js / [%js] / … and the obj##meth / obj##.prop operators
//   - the name bound by let / and (function names)
(function () {
  var oc = window.hljs && hljs.getLanguage && hljs.getLanguage("ocaml");
  if (oc && oc.contains) {
    var rules = [];
    var lead = "(?:let|and|val|module|open|include|method|class|type|exception|fun)";
    // eliom: whole `let%client` (etc.) and bare `%client` -> per-side colour.
    // %rpc gets its own class; the stylesheet gives it the same green as %shared
    // (a server-defined call exposed to the client) instead of the generic %xxx keyword.
    ["client", "server", "shared", "rpc"].forEach(function (s) {
      rules.push({ className: "eliom-" + s, begin: new RegExp("\\b" + lead + "%" + s + "\\b") });
    });
    ["client", "server", "shared", "rpc"].forEach(function (s) {
      rules.push({ className: "eliom-" + s, begin: new RegExp("%" + s + "\\b") });
    });
    // lwt: let*, and*, let+, and+ binding operators
    rules.push({ className: "keyword", begin: /\b(let|and)[*+]/ });
    // js_of_ocaml: obj##meth, obj##.prop
    rules.push({ className: "operator", begin: /##\.?/ });
    // eliom: ~%x client-value injection
    rules.push({ className: "subst", begin: /~%[A-Za-z_][\w']*/ });
    // labelled / optional arguments: ~name(:) and ?name(:)  (after ~%x, so it
    // never swallows a client-value injection; label names are lowercase idents)
    rules.push({ className: "label", begin: /[~?][a-z_][\w']*:?/ });
    // any other ppx extension (%lwt, %js, %rpc, …) -- LAST so the specific rules win
    rules.push({ className: "keyword", begin: /%[a-z]+/ });
    oc.contains.unshift.apply(oc.contains, rules);
    // the name bound by let / let%x / let* / and -> a function/title (lookbehind
    // may be unsupported on old browsers; guard so the rest still applies)
    try {
      // The bound name(s) after let/and -> title (orange). Covers:
      //   let f x y = ...        -> f only (x y are parameters)
      //   let p, r, s = ...      -> p, r, s (top-level tuple binding)
      //   let (p, r) = ...       -> p, r   (parenthesised tuple binding)
      // but NOT a tuple PARAMETER: in `let f (p, r) = ...` a name precedes the
      // paren, so the `\(?` anchored right after let/and cannot reach p/r, and
      // f alone stays coloured.
      // `(?:rec\s+)?` lets the name be found after `let rec`; the negative
      // lookahead then keeps the `rec`/`module` keywords themselves uncoloured.
      var lead = "\\b(?:let|and)(?:%[a-z]+|[*+])?\\s+(?:rec\\s+)?";
      // first name, possibly the first one inside a parenthesised tuple; never a
      // bare `rec`/`module` keyword (e.g. `let rec f`, `let (module M)`).
      oc.contains.unshift({
        className: "title",
        begin: new RegExp("(?<=" + lead + "\\(?\\s*)(?!(?:module|rec)\\b)[a-z_][\\w']*"),
      });
      // the following tuple names, reached through identifiers/commas/spaces only
      // (no further parens, and never across `=`), so only genuine tuple bindings
      // get every name coloured.
      oc.contains.unshift({
        className: "title",
        begin: new RegExp("(?<=" + lead + "\\(?[\\w\\s,']*,\\s*)[a-z_][\\w']*"),
      });
    } catch (e) { /* lookbehind unsupported: skip function-name highlighting */ }
    hljs.registerLanguage("ocaml", function () { return oc; });
  }
  if (window.hljs) {
    if (document.readyState === "loading")
      document.addEventListener("DOMContentLoaded", function () { hljs.highlightAll(); });
    else hljs.highlightAll();
  }
})();
|hl}

(* the per-page template (chrome around the odoc content); {{menu}}, {{leftnav}},
   {{base}}, {{mdlink}}, {{title}}, {{banner}}, {{preamble}}, {{content}} are
   filled by Assemble. *)
let template ?(body_extra = "") (c : Config.t) =
  (* The highlight starter is always shipped per build (Build.run writes
     wodoc-highlight.js next to each version) and linked version-relatively, so a
     frozen version keeps the highlighter it was built with. (highlight <file>)
     only chooses WHICH file is shipped under that name, not where it loads from. *)
  let hl = "  <script src=\"{{base}}/wodoc-highlight.js\"></script>\n" in
  (* the stylesheet <link>s. With no (css …) configured, ship and link the
     built-in default theme (wodoc.css). Otherwise honour the configured hrefs:
     a relative one is made per-page relative with {{base}} (and copied into the
     output by Build.run), an absolute (/…) or URL one is emitted verbatim. *)
  let css_links =
    String.concat ""
      (List.map
         (fun href ->
            let h = if is_external href then href else "{{base}}/" ^ href in
            Printf.sprintf "  <link rel=\"stylesheet\" href=\"%s\"/>\n" h)
         (if c.css = [] then ["wodoc.css"] else c.css))
  in
  Printf.sprintf
    {|<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8"/>
  <meta name="viewport" content="width=device-width,initial-scale=1.0"/>
  <title>{{title}} — %s</title>
%s{{mdlink}}  <script src="{{base}}/highlight.pack.js"></script>
%s</head>
<body class="wodoc-page wodoc-doc wodoc-project-%s%s">
  {{menu}}

  <div class="project-page">
    <div class="twocols">
      <nav class="leftcol">
        {{leftnav}}
      </nav>
      <article class="rightcol">
        {{banner}}{{preamble}}
        {{content}}
      </article>
    </div>
  </div>

  <script>
    var wodocPub = "%s";
    // Switch version: keep the current page, swapping only the version segment,
    // unless that page does not exist in the target version (a renamed module,
    // a merged manual page): then go to that version's index.
    function wodocVersion(v) {
      if (!v) return;
      var re = new RegExp('^(' + wodocPub + '/)[^/]+');
      var p = location.pathname;
      var home = wodocPub + '/' + v + '/index.html';
      if (!re.test(p)) { location.href = home; return; }
      var target = p.replace(re, '$1' + v);
      fetch(target, { method: 'HEAD' })
        .then(function (r) { location.href = r.ok ? target : home; })
        .catch(function () { location.href = target; });
    }
    // Build the version <select> from the project's versions.json (the single
    // source of truth, refreshed on every build/release), so even older frozen
    // pages list the current set. Falls back to the baked <option>s on failure.
    (function () {
      var seg = (location.pathname.match(
        new RegExp('^' + wodocPub + '/([^/]+)')) || [])[1];
      function select(sel) {
        var i;
        for (i = 0; i < sel.options.length; i++)
          if (sel.options[i].value === seg) { sel.selectedIndex = i; return; }
        if (seg) {
          var o = document.createElement('option');
          o.value = seg; o.textContent = seg; o.selected = true;
          sel.insertBefore(o, sel.firstChild);
        }
      }
      fetch(wodocPub + '/versions.json')
        .then(function (r) { if (!r.ok) throw 0; return r.json(); })
        .then(function (m) {
          var list = m.list || [], latest = m.latest;
          document.querySelectorAll('.wodoc-version').forEach(function (sel) {
            sel.innerHTML = '';
            list.forEach(function (v) {
              var o = document.createElement('option');
              if (v === latest) { o.value = 'latest'; o.textContent = v + ' (latest)'; }
              else { o.value = v; o.textContent = v; }
              sel.appendChild(o);
            });
            select(sel);
          });
        })
        .catch(function () {
          document.querySelectorAll('.wodoc-version').forEach(select);
        });
    })();
  </script>
</body>
</html>
|}
    (esc c.title) css_links hl c.project body_extra c.url_prefix

(* the version <select> block (shared by the normal and per-variant left
   columns).
   The entry that the [latest] symlink targets is rendered with value "latest"
   (so it keeps the canonical /<project>/latest/ URL) and labelled "<v> (latest)".
   This is only the static fallback baked into the page: the script rebuilds the
   list from versions.json at load time so it stays fresh after future releases. *)
let docversion ~latest names =
  let b = Buffer.create 256 in
  let add s = Buffer.add_string b s; Buffer.add_char b '\n' in
  add "<div class=\"docversion\">";
  add "  <label>Version:";
  add
    "    <select class=\"wodoc-version\" onchange=\"wodocVersion(this.value)\">";
  List.iter
    (fun v ->
       let value, label =
         if Some v = latest then "latest", v ^ " (latest)" else v, v
       in
       add
         (Printf.sprintf "      <option value=\"%s\">%s</option>" value
            (esc label)))
    names;
  add "    </select>";
  add "  </label>";
  add "</div>";
  Buffer.contents b

let page_toc =
  "<div class=\"page-toc\">\n  <h3>On this page</h3>\n  {{toc}}\n</div>\n"

(* an entry path is emitted verbatim when absolute ([/…]) or a URL, else made
   relative to the version root with the per-page [{{base}}] hole. *)
let nav_href path = if is_external path then path else "{{base}}/" ^ path

(* a single config-driven nav entry as an <li> at indent level [ml]. The
   data-wodoc-page key is the entry's own (local) path, so it is UNIQUE per entry:
   the page picks the single longest-prefix match (see [current_of_page]) rather
   than every entry that shares a hand-written id. Cross-project / absolute links
   get no key (they are never "current"). *)
let nav_link ml (e : Config.entry) =
  let dwp =
    if is_external e.path
    then ""
    else Printf.sprintf " data-wodoc-page=\"%s\"" e.path
  in
  Printf.sprintf "<li class=\"ml%d\"%s><a href=\"%s\">%s</a></li>\n" ml dwp
    (nav_href e.path) (esc e.label)

(* render a section body into [b] at indent level [ml]: consecutive [Link]s share
   one [<ul class="api-section">]; a [Group] closes it, emits an [<h4>] sub-heading
   (a link to the group's index page, if it has one) and recurses one level
   deeper. [ml] feeds the CSS [.mlN] padding (3 = manual top level, deeper groups
   4, 5, …; 2 = an api section's flush level). *)
let rec render_items b ml (items : Config.expanded Config.item list) =
  let add s = Buffer.add_string b s; Buffer.add_char b '\n' in
  let ul = ref false in
  let close () =
    if !ul
    then (
      add "</ul>";
      ul := false)
  in
  List.iter
    (function
      | Config.Link e ->
          if not !ul
          then (
            add "<ul class=\"api-section\">";
            ul := true);
          Buffer.add_string b (nav_link ml e)
      | Config.Group {heading; index; items} ->
          close ();
          add
            (match index with
            | None ->
                Printf.sprintf "<h4 class=\"ml%d\">%s</h4>" ml (esc heading)
            | Some p ->
                Printf.sprintf
                  "<h4 class=\"ml%d\" data-wodoc-page=\"%s\"><a href=\"%s\">%s</a></h4>"
                  ml p (nav_href p) (esc heading));
          render_items b (ml + 1) items
      | Config.Page_tree _ -> .)
    items;
  close ()

(* the manual left-nav block from the [(section …)] stanzas (the non-[api]
   sections of [(nav …)]): a [<nav class="api-nav manual-nav">]. Empty when the
   project declares no manual sections. Shared by the normal left column and the
   per-variant one (which used to take this from a wiki menu.wiki). *)
let manual_nav nav =
  let manual =
    List.filter (fun (s : Config.expanded Config.section) -> not s.api) nav
  in
  if manual = []
  then ""
  else begin
    let b = Buffer.create 512 in
    let add s = Buffer.add_string b s; Buffer.add_char b '\n' in
    add "<nav class=\"api-nav manual-nav\">";
    List.iter
      (fun (s : Config.expanded Config.section) ->
         add (Printf.sprintf "<h3>%s</h3>" (esc s.heading));
         render_items b 3 s.items)
      manual;
    add "</nav>";
    Buffer.contents b
  end

(* the left column: version selector + on-this-page + the [(nav …)] sections.
   {{base}} and {{toc}} stay as holes, filled per page by Assemble. *)
let leftnav ~latest nav names =
  let b = Buffer.create 1024 in
  let add s = Buffer.add_string b s; Buffer.add_char b '\n' in
  Buffer.add_string b (docversion ~latest names);
  Buffer.add_string b page_toc;
  Buffer.add_string b (manual_nav nav);
  let apis =
    List.filter (fun (s : Config.expanded Config.section) -> s.api) nav
  in
  List.iter
    (fun (s : Config.expanded Config.section) ->
       add "<nav class=\"api-nav\">";
       add (Printf.sprintf "<h3>%s</h3>" (esc s.heading));
       render_items b 2 s.items;
       add "</nav>")
    apis;
  Buffer.contents b

(* the version [latest] points at (its symlink target's basename), e.g. "2.3";
   None when there is no [latest] symlink (no release yet) or it is unreadable. *)
let latest_target ~root =
  try Some (Filename.basename (Unix.readlink (Filename.concat root "latest")))
  with _ -> None

(* [point_latest ~root version] makes [<root>/latest] a symlink to [version].
   A [latest] that is not a symlink (a stale copy of a version directory, left by
   an older doc setup) is replaced, with a note: [ln -sfn] would create the link
   INSIDE it, and [/latest/] would keep serving the stale copy. *)
let point_latest ~root version =
  let latest = Filename.concat root "latest" in
  (match Unix.lstat latest with
  | {Unix.st_kind = Unix.S_LNK; _} -> Unix.unlink latest
  | _ ->
      Printf.eprintf "wodoc: %s is not a symlink: replacing it by one to %s\n"
        latest version;
      if Sys.command ("rm -rf " ^ Filename.quote latest) <> 0
      then (
        Printf.eprintf "wodoc: cannot remove %s\n" latest;
        exit 1)
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ());
  Unix.symlink version latest

(* numeric-aware comparison of version strings, component by component on '.'
   ("12.0.1" > "2.0"); non-numeric components fall back to string compare. *)
let compare_version a b =
  let rec cmp = function
    | x :: xs, y :: ys ->
        let c =
          match int_of_string_opt x, int_of_string_opt y with
          | Some i, Some j -> compare i j
          | _ -> compare x y
        in
        if c <> 0 then c else cmp (xs, ys)
    | [], [] -> 0
    | [], _ -> -1
    | _, [] -> 1
  in
  cmp (String.split_on_char '.' a, String.split_on_char '.' b)

(* ordered menu entries for [root] (the project dir holding the version dirs):
   "dev" first, then the real version dirs newest-first. A dir counts as a
   version only if it is itself a wodoc build (it carries wodoc-highlight.js):
   this skips the [latest] symlink and any source/asset dirs sitting alongside.
   [extra] forces names in even if their dir is not built yet (the label being
   built, whose tree may still be incomplete when this is first computed). *)
let version_names ~root ?(extra = []) () =
  let dirs =
    if Sys.file_exists root
    then
      Array.to_list (Sys.readdir root)
      |> List.filter (fun d ->
        d <> "latest"
        (* skip internal/staging dirs (e.g. the _staging copy a release builds
           from): they are full wodoc builds, so they'd otherwise pass the
           wodoc-highlight.js test and leak into versions.json. *)
        && (not (String.length d > 0 && d.[0] = '_'))
        && Sys.is_directory (Filename.concat root d)
        && Sys.file_exists
             (Filename.concat (Filename.concat root d) "wodoc-highlight.js"))
    else []
  in
  let all = List.sort_uniq compare (extra @ dirs) in
  let devs, vers = List.partition (fun d -> d = "dev") all in
  devs @ List.sort (fun a b -> compare_version b a) vers

(* the menu names next to [out] (its siblings), plus the [label] being built *)
let versions ~out ~label =
  version_names ~root:(Filename.dirname out) ~extra:[label] ()

(* versions.json at the project root: the single source of truth the page script
   reads to (re)build the version <select>. Regenerated on every build and every
   release, so a release only has to rewrite this one file (no page rewriting). *)
let write_manifest ~root =
  let names = version_names ~root () in
  let latest =
    match latest_target ~root with Some v -> "\"" ^ v ^ "\"" | None -> "null"
  in
  let list =
    "[" ^ String.concat "," (List.map (fun s -> "\"" ^ s ^ "\"") names) ^ "]"
  in
  write_file
    (Filename.concat root "versions.json")
    (Printf.sprintf "{\"latest\":%s,\"list\":%s}\n" latest list)

(* 404.html at the project root, which GitHub Pages serves for any missing path
   of the site. Pages move between versions (a renamed module, a merged manual
   page) and a frozen version keeps the selector it was built with, which swaps
   only the version segment, so a switch from such a page lands on a missing
   one; old external links do too. The page sends the reader to the index of
   the version they asked for, or to the latest one. It does not know its own
   deploy path: the project prefix is the shortest prefix of the requested path
   that serves a versions.json, and the segment after it is the version. A
   generated artifact, never customised, so always (over)written. *)
let not_found_page =
  {|<!DOCTYPE html>
<html><head><meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1.0"/>
<meta name="robots" content="noindex"/>
<title>Page not found</title></head>
<body>
<p id="wodoc-404">This page does not exist in this version of the documentation.</p>
<script>
(function () {
  var segs = location.pathname.split('/').filter(function (s) { return s; });
  var msg = document.getElementById('wodoc-404');
  function go(url, text) {
    if (url === location.pathname) return;
    var a = document.createElement('a');
    a.href = url; a.textContent = text;
    msg.appendChild(document.createTextNode(' '));
    msg.appendChild(a);
    location.replace(url);
  }
  // the first [i] segments are tried as the project prefix
  function probe(i) {
    if (i >= segs.length) return;
    var base = segs.slice(0, i).map(function (s) { return '/' + s; }).join('');
    fetch(base + '/versions.json')
      .then(function (r) { if (!r.ok) throw 0; return r.json(); })
      .then(function (m) {
        var v = segs[i], list = m.list || [];
        var home = function (v) { return base + '/' + v + '/index.html'; };
        // a page missing from a known version: that version's index;
        // otherwise (unknown version, or its index itself missing): latest
        if (!(v === 'latest' || list.indexOf(v) >= 0)
            || home(v) === location.pathname)
          v = m.latest ? 'latest' : list[0];
        if (v)
          go(home(v), 'Go to the index of version '
             + (v === 'latest' ? m.latest : v) + '.');
      }, function () { probe(i + 1); });
  }
  probe(0);
})();
</script>
</body>
</html>
|}

let write_not_found ~root =
  write_file (Filename.concat root "404.html") not_found_page

(* Fetch the root-absolute assets the built pages reference (/css/…, /img/…, …)
   from the menu URL's site, into the parent of [out], so the result is viewable
   with a static server rooted there (the pages use absolute /css//img/ paths
   that are served by the real site but 404 on a bare local build). *)
let asset_re =
  Str.regexp
    "\\(href\\|src\\)=\"\\(/[^\"]+\\.\\(css\\|js\\|svg\\|png\\|jpe?g\\|gif\\|ico\\|woff2?\\|ttf\\)\\)\""

let local_assets ~menu ~out =
  match if is_url menu then origin_of menu else None with
  | None ->
      prerr_endline
        "wodoc build --local: --menu must be an http(s) URL to fetch assets; skipped"
  | Some origin ->
      let root = Filename.dirname out in
      let paths = Hashtbl.create 64 in
      let rec scan dir =
        Array.iter
          (fun e ->
             let p = Filename.concat dir e in
             if Sys.is_directory p
             then scan p
             else if Filename.check_suffix p ".html"
             then
               let s = read_file p in
               let i = ref 0 in
               try
                 while true do
                   ignore (Str.search_forward asset_re s !i);
                   Hashtbl.replace paths (Str.matched_group 2 s) ();
                   i := Str.match_end ()
                 done
               with Not_found -> ())
          (Sys.readdir dir)
      in
      scan out;
      Hashtbl.iter
        (fun path () ->
           let dst = root ^ path in
           mkdir_p (Filename.dirname dst);
           ignore
             (Sys.command
                (Printf.sprintf "curl -fsSL %s -o %s 2>/dev/null"
                   (Filename.quote (origin ^ path))
                   (Filename.quote dst))))
        paths;
      (* the pages use absolute /css//img/ paths, so the server must be rooted at
         [root] (the parent of <out>), not at <out> itself — spell it out. *)
      Printf.eprintf
        "wodoc build --local: fetched %d shared assets into %s\n\  preview:  (cd %s && python3 -m http.server)  then open  http://localhost:8000/%s/\n"
        (Hashtbl.length paths) root (Filename.quote root)
        (Filename.basename out)

(* ---- API variants ----
   A package can publish its API as several libraries sharing module names: the
   server and client sides of an Eliom app ([eliom.server]/[eliom.client]), a
   Unix and a browser implementation ([foo.unix]/[foo.js]), and so on. Built
   with odoc_driver --remap. Each variant gets its own API nav (from a curated
   index), a body class and a link of the variant switch; the manual nav is
   shared. *)

(* a page's top directory ([<pkg>.<key>…/…]); None for a root manual page *)
let topdir rel =
  match String.index_opt rel '/' with
  | Some i -> Some (String.sub rel 0 i)
  | None -> None

(* the variant a top dir belongs to: the variant whose lib it is, or a
   sub-library of ([eliom.server] but also [eliom.server.monitor] → server).
   The longest such lib wins: with variants [foo] and [foo.js], [foo.js/] is
   the second one, not a sub-library of the first. *)
let variant_for (variants : Config.variant list) td =
  List.fold_left
    (fun best (v : Config.variant) ->
       let longer =
         match best with
         | Some (b : Config.variant) ->
             String.length v.lib > String.length b.lib
         | None -> true
       in
       if longer && (td = v.lib || String.starts_with ~prefix:(v.lib ^ ".") td)
       then Some v
       else best)
    None variants

(* the key of the variant a page belongs to (by its top dir), "" for the manual
   / other libs *)
let variant_of variants rel =
  match topdir rel with
  | None -> ""
  | Some td -> (
    match variant_for variants td with Some v -> v.key | None -> "")

let drop_prefix p str =
  if String.starts_with ~prefix:p str
  then String.sub str (String.length p) (String.length str - String.length p)
  else str

(* where a page leads in variant [o] *)
type variant_target =
  | Same_page of string  (** the same page in that variant *)
  | Variant_index of string  (** the page has no counterpart there: its index *)

(* the index page of variant [o]: its wrapper module's page if that page was
   built ([exists]), else its library's *)
let variant_index ~exists (o : Config.variant) =
  let wrapper_index = o.lib ^ "/" ^ o.wrapper ^ "/index.html" in
  if o.wrapper <> "" && exists wrapper_index
  then wrapper_index
  else o.lib ^ "/index.html"

(* the top dir and variant of an API page; None for a manual page *)
let page_variant variants rel =
  Option.bind (topdir rel) (fun td ->
    Option.map (fun v -> td, v) (variant_for variants td))

(* the page [rel] of variant [v], under top dir [td], in variant [o]: the same
   path under [o]'s library (a sub-library [<v.lib>.x] maps to [<o.lib>.x]) if
   that page was built ([exists]), else [o]'s index *)
let variant_target ~exists ~td (v : Config.variant) rel (o : Config.variant) =
  let twin = o.lib ^ drop_prefix v.lib td ^ "/" ^ drop_prefix (td ^ "/") rel in
  if exists twin
  then Same_page twin
  else Variant_index (variant_index ~exists o)

(* whether variant [o] may hold the counterparts of the pages of variant [v]:
   another variant under the same wrapper module (a ppx, under another one, has
   none) *)
let counterpart (v : Config.variant) (o : Config.variant) =
  o.key <> v.key && o.wrapper = v.wrapper

(* the notice above the title of an API page: the variant it documents, the
   variant's note, and a link to each counterpart variant (to the same page when
   it exists there). "" for a manual page. *)
let variant_notice (variants : Config.variant list) ~exists ~base rel =
  match page_variant variants rel with
  | None -> ""
  | Some (td, v) ->
      let link (o : Config.variant) =
        match variant_target ~exists ~td v rel o with
        | Same_page p ->
            Printf.sprintf "<a href=\"%s/%s\">See this page in the %s</a>." base
              p (esc o.heading)
        | Variant_index p ->
            Printf.sprintf
              "This page has no equivalent in the <a href=\"%s/%s\">%s</a>."
              base p (esc o.heading)
      in
      let others = List.filter (counterpart v) variants in
      String.concat ""
        ([ Printf.sprintf
             "<div class=\"wodoc-variant-notice wodoc-variant-notice-%s\" role=\"note\">\n"
             v.key
         ; Printf.sprintf
             "<p>You are reading the <strong>%s</strong> documentation.%s</p>\n"
             (esc v.heading)
             (if v.note = "" then "" else " " ^ esc v.note) ]
        @ List.map (fun o -> "<p>" ^ link o ^ "</p>\n") others
        @ ["</div>\n"])

(* the variant switch, shown above the api nav: one link per variant, to the
   same page in a counterpart variant when it exists there, else to that
   variant's index. The link of the page's own variant is [current]. *)
let variant_switch (variants : Config.variant list) ~exists ~base rel =
  let page = page_variant variants rel in
  let link (o : Config.variant) =
    let current, target =
      match page with
      | Some (_, v) when v.key = o.key -> true, rel
      | Some (td, v) when counterpart v o ->
          let (Same_page p | Variant_index p) =
            variant_target ~exists ~td v rel o
          in
          false, p
      | Some _ | None -> false, variant_index ~exists o
    in
    let cls, aria =
      if current then " current", " aria-current=\"page\"" else "", ""
    in
    Printf.sprintf "  <a class=\"wodoc-variant-%s%s\"%s href=\"%s/%s\">%s</a>\n"
      o.key cls aria base target (esc o.heading)
  in
  String.concat ""
    (("<div class=\"wodoc-variant-switch\">\n" :: List.map link variants)
    @ ["</div>\n"])

(* the left column of a page of a project with variants: version selector +
   switch + on-this-page + the shared manual nav + the API nav of its variant *)
let variant_leftnav ~version_sel ~switch ~manual_nav ~api_nav =
  String.concat "" [version_sel; switch; page_toc; manual_nav; "\n"; api_nav]

(* the nav id to highlight: an API page's module path (under <topdir>/<wrapper>/,
   dotted), or a root manual page's own name (matching the config nav / Nav.api). *)
let variant_current variants rel =
  match topdir rel with
  | None ->
      rel (* root manual page: matches manual_nav's data-wodoc-page = path *)
  | Some td ->
      let wrapper =
        match variant_for variants td with Some v -> v.wrapper | None -> ""
      in
      let rest = drop_prefix (td ^ "/") rel in
      let rest =
        if wrapper = "" then rest else drop_prefix (wrapper ^ "/") rest
      in
      let rest =
        if Filename.check_suffix rest "/index.html"
        then Filename.chop_suffix rest "/index.html"
        else rest
      in
      String.map (fun c -> if c = '/' then '.' else c) rest

(* the local (relative) page paths of the nav, in declaration order: its
   entries and the index pages of its groups. Cross-project / absolute entries
   are left out: they are never "current" and have no twin in this project. *)
let nav_paths nav =
  let local p = p <> "" && not (is_external p) in
  let rec items : Config.expanded Config.item list -> string list = function
    | [] -> []
    | Config.Link e :: t -> (if local e.path then [e.path] else []) @ items t
    | Config.Group {index; items = sub; _} :: t ->
        (match index with Some p when local p -> [p] | _ -> [])
        @ items sub @ items t
    | Config.Page_tree _ :: _ -> .
  in
  List.concat_map
    (fun (s : Config.expanded Config.section) -> items s.items)
    nav

(* drop a trailing "index.html" so a directory page compares as its directory *)
let strip_index p =
  if Filename.check_suffix p "index.html"
  then Filename.chop_suffix p "index.html"
  else p

(* the data-wodoc-page key to highlight for the page deployed at [orel]: the nav
   entry whose path is the longest prefix of — or an exact match for — the page.
   Computed statically so exactly ONE left-nav entry is marked. "" if none. *)
let current_of_page orel paths =
  let pp = strip_index orel in
  fst
    (List.fold_left
       (fun (best, blen) ep ->
          let e = strip_index ep in
          let m =
            pp = e
            || String.length e > 0
               && e.[String.length e - 1] = '/'
               && String.starts_with ~prefix:e pp
          in
          if m && String.length e > blen
          then ep, String.length e
          else best, blen)
       ("", -1) paths)

(* Map an odoc HTML page path to its Markdown twin. odoc's html-generate NESTS
   module pages ([Mod/Sub/index.html]) while markdown-generate FLATTENS them
   ([Mod-Sub.md]), keeping the lowercase page/package directories. So: drop the
   [.html]; drop a trailing [index] (unless it is the whole path); collapse the
   trailing run of Capitalised module segments with [-]; keep the lowercase
   prefix; append [.md]. e.g. [pkg/Nest/Sub/index.html] -> [pkg/Nest-Sub.md];
   [pkg/intro.html] -> [pkg/intro.md]. *)
let md_twin rel =
  let rel =
    if Filename.check_suffix rel ".html"
    then Filename.chop_suffix rel ".html"
    else rel
  in
  let is_mod s = s <> "" && s.[0] >= 'A' && s.[0] <= 'Z' in
  let rev = List.rev (String.split_on_char '/' rel) in
  (* drop the trailing [index] ONLY for a module page ([Mod/index] -> [Mod]); a
     manual [index] under a lowercase package dir ([pkg/index]) keeps its name. *)
  let rev =
    match rev with "index" :: (m :: _ as t) when is_mod m -> t | r -> r
  in
  let rec take_mods acc = function
    | s :: t when is_mod s -> take_mods (s :: acc) t
    | rest -> acc, rest
  in
  let mods, rest_rev = take_mods [] rev in
  let prefix = List.rev rest_rev in
  let flat = String.concat "-" mods in
  (match prefix, flat with
    | [], f -> f
    | p, "" -> String.concat "/" p
    | p, f -> String.concat "/" p ^ "/" ^ f)
  ^ ".md"

(* the per-page [<link rel="alternate" type="text/markdown">] pointing at the
   page's markdown twin, emitted only when that twin was actually produced.
   [rel] is relative to [src] (used to probe [md_src], which parallels it);
   [base]/[orel] give the page's output position (the md tree is copied to [out]
   with the same [strip], so the twin sits at [base]/[md_twin orel]). *)
let md_alternate ~md_src ~base ~rel ~orel =
  match md_src with
  | Some root when Sys.file_exists (Filename.concat root (md_twin rel)) ->
      Printf.sprintf
        "  <link rel=\"alternate\" type=\"text/markdown\" href=\"%s/%s\"/>\n"
        base (md_twin orel)
  | _ -> ""

(* the markdown paths of the project's nav entries, in declaration order — the
   preferred Manual ordering for the llms.txt index ({!Llms.write}). *)
let nav_md_order nav = List.map md_twin (nav_paths nav)

(* [run cfg ~src ~out ~label ~menu ~set_latest ~strict_refs ~dep_pins]: assemble
   [src] (an odoc _html tree) into [out]/<label-relative> using the project
   [cfg]. [dep_pins] maps the directory of a hosted project to the version its
   links go to, instead of [latest] (or [dev] for a [dev] build). *)
(* Raised when the Markdown tree the build was handed turns out to be missing or
   empty. The .md twins and llms.txt are published files and a version directory
   is deployed wholesale (clean:true), so shipping the site without them would
   delete the twins already online: better to stop and say so. *)
exception Missing_markdown of string

let run
      (c : Config.t)
      ~src
      ~md_src
      ~md_package
      ~out
      ~label
      ~menu
      ~assets_dir
      ~local
      ~set_latest
      ~strict_refs
      ~dep_pins
  =
  mkdir_p out;
  (* no --menu given: use the built-in default top bar (Theme.menu) *)
  let menu_html = if menu = "" then Theme.menu else read_menu menu in
  let subproject =
    Printf.sprintf "<p class=\"logo-subproject\">%s</p>" (esc c.title)
  in
  let vs = versions ~out ~label in
  let latest = latest_target ~root:(Filename.dirname out) in
  (* manual-root: strip the leading <package>/ from output paths, nav links and
     the landing so a single-package project deploys at the version ROOT (like
     eliom's odoc-driver layout). The package's internal links are relative, so
     stripping the same prefix from every page keeps them valid. *)
  let strip_pfx =
    if c.manual_root
    then Some ((match c.packages with p :: _ -> p | [] -> c.project) ^ "/")
    else None
  in
  let strip rel =
    match strip_pfx with
    | Some p when String.starts_with ~prefix:p rel ->
        String.sub rel (String.length p) (String.length rel - String.length p)
    | _ -> rel
  in
  (* the left-nav sections: page trees expanded from odoc_driver's sidebar.json
     (see {!Page_tree}), then every local path stripped like the pages it
     names *)
  let rec expand (items : string Config.item list) :
    Config.expanded Config.item list
    =
    List.concat_map
      (function
        | Config.Link e -> [Config.Link e]
        | Config.Group g -> [Config.Group {g with items = expand g.items}]
        | Config.Page_tree index -> Page_tree.items ~src index)
      items
  in
  let rec strip_items (items : Config.expanded Config.item list) =
    List.map
      (function
        | Config.Link e -> Config.Link {e with path = strip e.path}
        | Config.Group g ->
            Config.Group
              { g with
                index = Option.map strip g.index
              ; items = strip_items g.items }
        | Config.Page_tree _ -> .)
      items
  in
  (* without a [(nav …)] stanza, the manual tree odoc builds, when odoc_driver
     wrote its sidebar.json *)
  let nav =
    match c.nav with
    | Some nav -> nav
    | None when Page_tree.has_sidebar ~src "index.html" ->
        [ { Config.heading = c.title
          ; api = false
          ; items = [Config.Page_tree "index.html"] } ]
    | None -> []
  in
  let sections =
    List.map
      (fun (s : string Config.section) ->
         {s with items = strip_items (expand s.items)})
      nav
  in
  (* a page listed twice (a hand-written link to a page of a page tree, two
     overlapping page trees) would be highlighted twice on its own pages *)
  (let seen = Hashtbl.create 64 in
   List.iter
     (fun p ->
        match Hashtbl.find_opt seen p with
        | None -> Hashtbl.add seen p false
        | Some false ->
            Printf.eprintf
              "wodoc: warning: %s is listed more than once in the left navigation\n"
              p;
            Hashtbl.replace seen p true
        | Some true -> ())
     (nav_paths sections));
  let c = {c with landing = strip c.landing} in
  (* blog: discover the dated posts (newest first) and splice a generated nav
     section into the left nav, so every page's left column lists them and the
     per-page "current" highlight can match a post page. *)
  let blog_posts = match c.blog with Some b -> Blog.posts b | None -> [] in
  let sections =
    match c.blog with
    | Some b when blog_posts <> [] -> sections @ [Blog.nav_section b blog_posts]
    | _ -> sections
  in
  (* the "latest posts" fragment that the {%wodoc:blog-latest%} marker expands to,
     per page (the link base differs by page depth); a no-op without a blog. *)
  let expand_blog ~base page =
    match c.blog with
    | Some b ->
        Blog.expand ~fragment:(Blog.latest_fragment ~base b blog_posts) page
    | None -> page
  in
  (* direct-mld build (manual-only/archived): the pages ARE the manual and the
     landing index.html is a real page, so keep it and write no redirect. *)
  let mld_mode = c.mld_dir <> None in
  (* the root index.html of [src] is a real page in a direct-mld build, and in a
     single-package odoc-driver build, whose [src] is the package's own subtree
     ([_wodoc-html/<pkg>]): its index.mld. The root of [dune build @doc]'s tree,
     and of a multi-package odoc-driver one, holds odoc's package list. *)
  let root_index_is_page =
    mld_mode || (c.odoc_driver <> None && c.packages = [])
  in
  (* the pages to assemble: the explicit (packages …) subtrees, or — by default —
     every .html odoc produced (recursively), skipping its support assets and the
     top-level package-list index (replaced by the redirect below). Default covers
     both API under package dirs AND manual pages that odoc emits at the root. *)
  let rels =
    if c.packages <> []
    then List.concat_map (html_files src) c.packages
    else
      let acc = ref [] in
      let rec walk rel =
        let abs = if rel = "" then src else Filename.concat src rel in
        if Sys.is_directory abs
        then
          Array.iter
            (fun e ->
               (* skip odoc's support assets and its rendered implementation
                  tree ([src/]): wodoc does not assemble source pages (they would
                  be empty), and their per-declaration "Source" links are stripped
                  in {!Render.html}, so the tree would only be dead weight. *)
               if not (rel = "" && (e = "odoc.support" || e = "src"))
               then walk (if rel = "" then e else Filename.concat rel e))
            (Sys.readdir abs)
        else if
          Filename.check_suffix rel ".html"
          && (root_index_is_page || rel <> "index.html")
        then acc := rel :: !acc
      in
      walk ""; List.sort compare !acc
  in
  (* A development manual documents development APIs, so it links into the other
     projects' [dev] docs; a released one into their [latest]. Every hosted
     project publishes both. [dep_pins] maps the directory of a hosted project
     to the version to link to instead: a manual for an older release
     describes the APIs of that release's dependencies, still deployed under
     their own version directory. *)
  let dep_version dir =
    match List.assoc_opt dir dep_pins with
    | Some v -> v
    | None -> if label = "dev" then "dev" else "latest"
  in
  (* The cross-reference post-pass, the same for every project shape: sibling
     packages of this doc first, then the cross-project [(hosted ..)] table.
     [variant] is the key of the page's variant, "" for a page that has none --
     every page of a project without [(variants)], and the manual pages of one
     with it; {!Resolve.dep_base} then picks the server library of a multilib
     target. Both passes read the reference sentinels {!Render} leaves, and so
     does the lint below; they go when the page is written. *)
  let resolve_refs ~base ~variant page =
    let page =
      if c.siblings = []
      then page
      else Resolve.html ~siblings:c.siblings ~base page
    in
    if c.hosted = []
    then page
    else
      Resolve.deps ~hosted:c.hosted ~relroot:(base ^ "/../..")
        ~version:dep_version ~side:variant ~self:c.project page
  in
  (* the per-page assembler: one shared nav (normal projects), or a
     per-variant template + nav for a project with variants. *)
  let assemble_page =
    match c.variants with
    | [] ->
        let tmpl = replace_hole (template c) "pub" c.url_prefix in
        (* left nav: version selector + on-this-page + the config-declared
           [(nav …)] sections. *)
        let nav = leftnav ~latest sections vs in
        let nav_paths = nav_paths sections in
        fun rel ->
          (* output position after manual-root stripping drives base/current *)
          let orel = strip rel in
          let base = base_of orel in
          (* the single left-nav entry to highlight: the longest-prefix match for
             this page among the config nav entries (so an "Overview" and a module
             page in the same package no longer light up together) *)
          let current = current_of_page orel nav_paths in
          let mdlink = md_alternate ~md_src ~base ~rel ~orel in
          let page =
            Assemble.page ~flat:c.flat ~base ~menu:menu_html ~subproject
              ~menu_current:c.menu_current ~leftnav:nav ~template:tmpl ~current
              ~mdlink
              (read_file (Filename.concat src rel))
          in
          let page = expand_blog ~base page in
          resolve_refs ~base ~variant:"" page
    | variants ->
        let version_sel = docversion ~latest vs in
        (* the shared manual nav comes from the config [(section …)] stanzas *)
        let manual_nav = manual_nav sections in
        (* a page the manual nav lists (also in a directory of a page tree, which
           [variant_current] would take for a library) is highlighted by its path *)
        let manual_paths = nav_paths sections in
        let current rel =
          if List.mem rel manual_paths
          then rel
          else variant_current variants rel
        in
        let default_variant =
          match variants with v :: _ -> v.key | [] -> ""
        in
        (* the pages this build assembles: the notice and the switch link a
           page's counterpart in another variant only if it is one of them *)
        let built =
          let t = Hashtbl.create (List.length rels) in
          List.iter (fun r -> Hashtbl.replace t r ()) rels;
          Hashtbl.mem t
        in
        let api_nav =
          List.map
            (fun (v : Config.variant) ->
               ( v.key
               , if Sys.file_exists v.indexdoc
                 then
                   Nav.api ~wrapper:v.wrapper ~heading:v.heading ~skip:v.skip
                     ~base:"{{base}}" ~lib:v.lib (read_file v.indexdoc)
                 else "" ))
            variants
        in
        let api_of key =
          match List.assoc_opt key api_nav with
          | Some n -> n
          | None ->
              Option.value ~default:"" (List.assoc_opt default_variant api_nav)
        in
        (* template cached by body class: there are at most a handful of
           distinct variants *)
        let tcache = Hashtbl.create 4 in
        let tmpl_of key =
          match Hashtbl.find_opt tcache key with
          | Some t -> t
          | None ->
              let body_extra = if key = "" then "" else " wodoc-" ^ key in
              let t =
                replace_hole (template ~body_extra c) "pub" c.url_prefix
              in
              Hashtbl.add tcache key t; t
        in
        fun rel ->
          let base = base_of rel in
          let variant = variant_of variants rel in
          (* manual/other pages have no variant colour but show the default api
             nav *)
          let nav_variant = if variant = "" then default_variant else variant in
          let mdlink = md_alternate ~md_src ~base ~rel ~orel:rel in
          let banner = variant_notice variants ~exists:built ~base rel in
          let leftnav =
            variant_leftnav ~version_sel
              ~switch:(variant_switch variants ~exists:built ~base rel)
              ~manual_nav ~api_nav:(api_of nav_variant)
          in
          let page =
            Assemble.page ~base ~menu:menu_html ~subproject
              ~menu_current:c.menu_current ~leftnav ~template:(tmpl_of variant)
              ~current:(current rel) ~mdlink ~banner
              (read_file (Filename.concat src rel))
          in
          let page = expand_blog ~base page in
          resolve_refs ~base ~variant page
  in
  (* markup that was meant to become a link or an image and did not: reported on
     every build, fatal with --strict-refs. References into dependencies the site
     does not host are counted apart -- expected, and unfixable here. See
     {!Lint}. *)
  let dead_refs = ref [] and dead_images = ref [] and foreign_refs = ref [] in
  (* An API page lives under a module directory -- a path segment starting with a
     capital; every other page is a manual one. That tells a dead page reference
     apart from a value odoc could not reach inside a signature. *)
  let in_api rel =
    List.exists
      (fun seg -> seg <> "" && seg.[0] >= 'A' && seg.[0] <= 'Z')
      (String.split_on_char '/' rel)
  in
  (* A library's index page repeats each module's synopsis, and odoc does not
     resolve the references inside those copies -- the module's own page does. So
     the references there are not diagnostics: they are already reported, or
     already links, where they belong. *)
  let is_library_index rel =
    Filename.basename rel = "index.html" && Filename.dirname rel <> "."
  in
  let pages =
    List.filter_map
      (fun rel ->
         if in_api rel
         then None
         else Some (Filename.remove_extension (Filename.basename rel)))
      rels
  in
  let ours rel =
    Resolve.is_ours ~hosted:c.hosted ~siblings:c.siblings ~self:c.project
      ~in_api:(in_api rel) ~pages
  in
  (* the version of each dependency the HTML links to on ocaml.org, so that the
     Markdown twins link to the same documentation *)
  let dep_versions = Hashtbl.create 16 in
  List.iter
    (fun rel ->
       let dst = Filename.concat out (strip rel) in
       mkdir_p (Filename.dirname dst);
       let page = assemble_page rel in
       List.iter
         (fun (pkg, v) ->
            if not (Hashtbl.mem dep_versions pkg)
            then Hashtbl.add dep_versions pkg v)
         (Resolve.ocaml_org_versions page);
       let note acc = function
         | [] -> ()
         | items -> acc := (strip rel, items) :: !acc
       in
       let dead, foreign =
         if is_library_index (strip rel)
         then [], []
         else Lint.unresolved_refs ~ours:(ours (strip rel)) page
       in
       note dead_refs dead;
       note foreign_refs foreign;
       note dead_images (Lint.wiki_images page);
       write_file dst (Resolve.strip_ref_marks page))
    rels;
  Lint.report ~strict:strict_refs !dead_images
    ("leftover wikicréole image", "leftover wikicréole images");
  Lint.report ~strict:strict_refs !dead_refs
    ("unresolved reference", "unresolved references");
  Lint.count !foreign_refs
    ( "reference into a dependency this site does not host"
    , "references into dependencies this site does not host" );
  (* the markdown twin tree: odoc's markdown backend emits a flat-module layout
     ([<pkg>/Mod-Sub.md]) parallel to the HTML one. Copy it next to the HTML,
     applying the same manual-root [strip] so the .md siblings land beside their
     .html pages, and re-aim the links that cross a package boundary
     ({!Resolve.markdown}). This is what AIs/LLMs consume; the per-page
     <link rel="alternate"> and the llms.txt index (below) point into it. *)
  (match md_src with
  | Some root ->
      if not (Sys.file_exists root)
      then raise (Missing_markdown ("no Markdown tree at " ^ root));
      (* odoc's links are relative to its whole output tree, one directory per
         package: [root] is either that tree, or the subtree of [md_package] *)
      let in_tree rel =
        match md_package with Some p -> p ^ "/" ^ rel | None -> rel
      in
      let own =
        match md_package with
        | Some p -> [p]
        | None ->
            List.filter
              (fun e -> Sys.is_directory (Filename.concat root e))
              (Array.to_list (Sys.readdir root))
      in
      let deployed t =
        match md_package with
        | Some p when String.starts_with ~prefix:(p ^ "/") t ->
            let n = String.length p + 1 in
            strip (String.sub t n (String.length t - n))
        | _ -> strip t
      in
      let versions = List.of_seq (Hashtbl.to_seq dep_versions) in
      let copied = ref 0 in
      let rec walk rel =
        let abs = if rel = "" then root else Filename.concat root rel in
        if Sys.is_directory abs
        then
          Array.iter
            (fun e -> walk (if rel = "" then e else Filename.concat rel e))
            (Sys.readdir abs)
        else if
          Filename.check_suffix rel ".md"
          (* odoc's package list, skipped like its HTML page above: it is no
             page of the manual, and a manual-root project's landing twin
             lands on the same [index.md] *)
          && (root_index_is_page || rel <> "index.md")
        then (
          let orel = strip rel in
          let dst = Filename.concat out orel in
          mkdir_p (Filename.dirname dst);
          (* the markers reach the twin verbatim: odoc's Markdown backend passes
             raw markup through. Render.markdown drops the presentational ones
             and keeps what carries content (see {!Render.markdown}). *)
          let twin =
            Resolve.markdown ~hosted:c.hosted ~versions ~version:dep_version
              ~own ~deployed ~base:(base_of orel) ~src:(in_tree rel) ~out:orel
              (Render.markdown (read_file abs))
          in
          write_file dst twin; incr copied)
      in
      walk "";
      (* An empty tree means the site would ship without a single twin, and
         Llms.write would leave no index behind: the pages the build was asked
         for are simply not there. *)
      if !copied = 0 then raise (Missing_markdown ("no .md page under " ^ root));
      (* the llms.txt / llms-full.txt index over the markdown tree just placed,
         so AIs/LLMs get a structured entry point and a single-file dump *)
      Llms.write ~out
        ~title:(Option.value ~default:c.title c.llms.llms_title)
        ~summary:c.llms.llms_summary
        ~landing:(Some (md_twin c.landing))
        ~order:(nav_md_order sections)
  | None -> ());
  (* blog posts: each post .mld is compiled straight with odoc (preprocess ->
     compile -> link -> html-generate, the direct-mld pipeline), then assembled
     with the same site chrome and the (blog-augmented) left nav, and written to
     <out>/<blog.out>/<slug>.html. Assembled as a normal (variant-less) page, so a
     blog works for any project type. *)
  (match c.blog with
  | Some _ when blog_posts <> [] ->
      let tmpl = replace_hole (template c) "pub" c.url_prefix in
      let nav = leftnav ~latest sections vs in
      let nav_paths = nav_paths sections in
      let work = "_wodoc-blog" in
      let odoc = Filename.concat work "odoc"
      and html = Filename.concat work "html" in
      let rec find_html dir =
        Array.to_list (Sys.readdir dir)
        |> List.concat_map (fun e ->
          let p = Filename.concat dir e in
          if Sys.is_directory p
          then find_html p
          else if Filename.check_suffix p ".html"
          then [p]
          else [])
      in
      List.iter
        (fun (p : Blog.post) ->
           ignore
             (Sys.command (Printf.sprintf "rm -rf %s" (Filename.quote work)));
           mkdir_p odoc;
           mkdir_p html;
           let pp = Filename.concat odoc ("pp-" ^ p.slug ^ ".mld") in
           write_file pp (Preprocess.string (read_file p.src));
           let odocf = Filename.concat odoc ("page-" ^ p.slug ^ ".odoc") in
           let odoclf = Filename.concat odoc ("page-" ^ p.slug ^ ".odocl") in
           let cmd =
             Printf.sprintf
               "odoc compile %s -I %s -o %s && odoc link %s -I %s -o %s && odoc html-generate %s -o %s"
               (Filename.quote pp) (Filename.quote odoc) (Filename.quote odocf)
               (Filename.quote odocf) (Filename.quote odoc)
               (Filename.quote odoclf) (Filename.quote odoclf)
               (Filename.quote html)
           in
           if Sys.command cmd <> 0
           then prerr_endline ("wodoc build: odoc failed on blog post " ^ p.src)
           else
             match find_html html with
             | [] ->
                 prerr_endline ("wodoc build: no HTML for blog post " ^ p.src)
             | hf :: _ ->
                 let orel = p.path in
                 let base = base_of orel in
                 let current = current_of_page orel nav_paths in
                 let page =
                   Assemble.page ~flat:c.flat ~base ~menu:menu_html ~subproject
                     ~menu_current:c.menu_current ~leftnav:nav ~template:tmpl
                     ~current (read_file hf)
                 in
                 let page = expand_blog ~base page in
                 let page =
                   Resolve.strip_ref_marks
                     (if c.siblings = []
                      then page
                      else Resolve.html ~siblings:c.siblings ~base page)
                 in
                 let dst = Filename.concat out orel in
                 mkdir_p (Filename.dirname dst);
                 write_file dst page)
        blog_posts;
      ignore (Sys.command (Printf.sprintf "rm -rf %s" (Filename.quote work)))
  | _ -> ());
  (* version root index.html: redirect to the landing page — UNLESS the landing
     IS this version-root index.html, i.e. a real manual page already written here
     (direct-mld builds, or manual-root single-package projects whose index.mld
     lands at the root). Writing the redirect would then clobber the real page and
     add a needless second hop. Body kept empty so the redirect flashes blank
     (instead of briefly showing "Redirecting…" text). *)
  let wrote_root_index =
    mld_mode
    || c.landing = "index.html"
       && List.exists (fun rel -> strip rel = "index.html") rels
  in
  if not wrote_root_index
  then
    write_file
      (Filename.concat out "index.html")
      (Printf.sprintf
         "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"/>\n<meta http-equiv=\"refresh\" content=\"0; url=%s\"/>\n<link rel=\"canonical\" href=\"%s\"/>\n<title>%s documentation</title></head>\n<body></body>\n</html>\n"
         c.landing c.landing (esc c.title));
  (* verbatim copies (frozen API snapshot, manual images, …) *)
  List.iter
    (fun (csrc, dest) ->
       if Sys.file_exists csrc
       then (
         (* replace [d], so a rebuild in the same output does not copy [csrc]
            inside the previous copy; {!Config} keeps [dest] strictly inside
            [out] *)
         let d = Filename.concat out dest in
         mkdir_p (Filename.dirname d);
         if
           Sys.command
             (Printf.sprintf "rm -rf %s && cp -a %s %s" (Filename.quote d)
                (Filename.quote csrc) (Filename.quote d))
           <> 0
         then (
           Printf.eprintf "wodoc build: static copy %s -> %s failed\n" csrc d;
           exit 1)))
    c.static_copy;
  (* the stylesheet: with no (css …) configured, ship the built-in default theme
     as wodoc.css; otherwise copy each configured RELATIVE css file (found next to
     the config) into the output, served per-version — so the themed site is
     self-contained and works at any deploy path. Absolute/URL hrefs are left to
     the site to serve. *)
  if c.css = []
  then write_file (Filename.concat out "wodoc.css") Theme.css
  else
    List.iter
      (fun href ->
         (* ship only relative hrefs that name a real file; absolute/URL hrefs are
            served by the site, an empty href is ignored. *)
         if href <> "" && not (is_external href)
         then
           let csrc = Filename.concat assets_dir href in
           if Sys.file_exists csrc
           then (
             let d = Filename.concat out href in
             mkdir_p (Filename.dirname d);
             ignore
               (Sys.command
                  (Printf.sprintf "cp -a %s %s" (Filename.quote csrc)
                     (Filename.quote d))))
           else
             prerr_endline
               (Printf.sprintf
                  "wodoc build: (css %s) not found next to the config; pages link it but it is not shipped"
                  href))
      c.css;
  (* assets: odoc's bundled highlighter + the project's highlight starter *)
  let sf = Filename.temp_file "wodoc-sf" "" in
  Sys.remove sf;
  (if
     Sys.command
       (Printf.sprintf "odoc support-files -o %s >/dev/null 2>&1"
          (Filename.quote sf))
     = 0
   then
     let pack = Filename.concat sf "highlight.pack.js" in
     if Sys.file_exists pack
     then write_file (Filename.concat out "highlight.pack.js") (read_file pack));
  (* the highlight starter, always shipped as wodoc-highlight.js: the project's
     (highlight <file>) override if any, else wodoc's built-in default *)
  let hl_js =
    match c.highlight with
    | Some h when Sys.file_exists (Filename.concat assets_dir h) ->
        read_file (Filename.concat assets_dir h)
    | _ -> default_highlight
  in
  write_file (Filename.concat out "wodoc-highlight.js") hl_js;
  (* manual assets (examples, images): `dune build @doc-manual` always writes
     them to _build/default/manual/files, regardless of whether the API was
     built by `dune build @doc` (src = _build/default/_doc/_html) or by
     odoc_driver (src = _wodoc-html/<pkg>), so use that canonical path. *)
  (match c.manual_files with
  | Some pkg ->
      let files = "_build/default/manual/files" in
      if Sys.file_exists files
      then begin
        let dst = Filename.concat out pkg in
        mkdir_p dst;
        ignore
          (Sys.command
             (Printf.sprintf "cp -RL %s %s 2>/dev/null || cp -R %s %s"
                (Filename.quote files) (Filename.quote dst)
                (Filename.quote files) (Filename.quote dst)))
      end
  | None -> ());
  (* direct-mld mode: pages live at the version root and reference their assets
     as [files/...] (relative to that root), so copy [<mld-dir>/files] verbatim
     to [<out>/files] when present *)
  (match c.mld_dir with
  | Some d when Sys.file_exists (Filename.concat d "files") ->
      let files = Filename.concat d "files" in
      let dst = Filename.concat out "files" in
      ignore
        (Sys.command
           (Printf.sprintf
              "rm -rf %s && { cp -RL %s %s 2>/dev/null || cp -R %s %s; }"
              (Filename.quote dst) (Filename.quote files) (Filename.quote dst)
              (Filename.quote files) (Filename.quote dst)))
  | _ -> ());
  if set_latest
  then begin
    point_latest ~root:(Filename.dirname out) label;
    (* project-root redirect: <project>/index.html -> latest/index.html. Stable
       target (always the `latest` symlink), so the project is reachable from
       ocsigen.org/wodoc/<project>/ regardless of which version was just built. *)
    write_file
      (Filename.concat (Filename.dirname out) "index.html")
      (Printf.sprintf
         "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"/>\n<meta http-equiv=\"refresh\" content=\"0; url=latest/index.html\"/>\n<link rel=\"canonical\" href=\"latest/index.html\"/>\n<title>%s documentation</title></head>\n<body></body>\n</html>\n"
         (esc c.title));
    write_not_found ~root:(Filename.dirname out)
  end;
  (* refresh the version manifest the page script reads (now that this build's
     dir and any new [latest] symlink are in place) *)
  write_manifest ~root:(Filename.dirname out);
  if local then local_assets ~menu ~out

(* [pin_deps ~dir] points the links of the version directory [dir] into the
   other projects' [dev] docs at their [latest] docs, and returns the number of
   pages rewritten. A [dev] build links against the dev docs of the projects it
   depends on (see [dep_version] in {!run}), and a release freezes [dev] without
   rebuilding it: the released pages would otherwise follow the development docs
   of their dependencies. Such a link is the one {!Resolve.deps} emits in an
   HTML page and {!Resolve.markdown} in a Markdown twin: relative, climbing from
   the page to the root of the co-located projects (the page's base, then
   [../..]), then into [<project>/dev/]. Only that exact climb is rewritten, so
   links within the version are left alone. [llms-full.txt] holds the twins of
   pages of every depth, so there any climb that ends in [../../<project>/dev/]
   is rewritten. *)
let pin_deps ~dir =
  let count = ref 0 in
  let rec walk rel =
    let abs = if rel = "" then dir else Filename.concat dir rel in
    if Sys.is_directory abs
    then
      Array.iter
        (fun e -> walk (if rel = "" then e else Filename.concat rel e))
        (Sys.readdir abs)
    else
      (* the text before [<project>/dev/] in such a link, as a regexp: the
         start of an HTML attribute or a Markdown link, then the climb *)
      let climb opening = Str.quote (opening ^ base_of rel ^ "/../../") in
      let before =
        if Filename.check_suffix rel ".html"
        then Some (climb "href=\"")
        else if rel = "llms-full.txt"
        then Some "](\\(\\./\\)?\\(\\.\\./\\)*\\.\\./\\.\\./"
        else if Filename.check_suffix rel ".md"
        then Some (climb "](")
        else None
      in
      match before with
      | None -> ()
      | Some before ->
          let re = Str.regexp (before ^ "[A-Za-z0-9_.-]+/dev/") in
          let page = read_file abs in
          let pinned =
            Str.global_substitute re
              (fun s ->
                 let m = Str.matched_string s in
                 (* the match ends with "/dev/" *)
                 String.sub m 0 (String.length m - 4) ^ "latest/")
              page
          in
          if pinned <> page then (write_file abs pinned; incr count)
  in
  walk ""; !count

(* [pin_version_deps ~site ~version]: {!pin_deps} on the already released
   [<site>/<version>], to repair a version frozen before [release] did it. *)
let pin_version_deps ~site ~version =
  let dir = Filename.concat site version in
  if version = "dev" || not (Sys.file_exists dir && Sys.is_directory dir)
  then (
    Printf.eprintf "wodoc pin-deps: %s is not a released version directory\n"
      dir;
    exit 1);
  Printf.eprintf "wodoc pin-deps: %d pages of %s now link to latest\n"
    (pin_deps ~dir) dir

(* [release ~site ~from ~version]: the stable-version release procedure. The CI
   only ever (re)builds [<site>/dev]; a stable version is a frozen snapshot of it.
   Copy [<site>/<from>] (default "dev") to [<site>/<version>], point its links
   into the other projects' dev docs at their latest ({!pin_deps}), repoint the
   [latest] symlink at it, and (re)write the project-root redirect and 404 page.
   Older version directories are left untouched. *)
let release ~site ~from ~version =
  let src = Filename.concat site from in
  if not (Sys.file_exists src)
  then (
    Printf.eprintf "wodoc release: source %s does not exist\n" src;
    exit 1);
  let dst = Filename.concat site version in
  ignore (Sys.command (Printf.sprintf "rm -rf %s" (Filename.quote dst)));
  if
    Sys.command
      (Printf.sprintf "cp -a %s %s" (Filename.quote src) (Filename.quote dst))
    <> 0
  then (
    Printf.eprintf "wodoc release: copy %s -> %s failed\n" src dst;
    exit 1);
  (* a frozen version links to the released docs of its dependencies *)
  let pinned = pin_deps ~dir:dst in
  if pinned > 0
  then
    Printf.eprintf
      "wodoc release: %d pages now link to the latest docs of their dependencies\n"
      pinned;
  point_latest ~root:site version;
  (* the project-root redirect points at the stable [latest] symlink, so it does
     not change between releases. Always (over)write it: a project migrated from
     an older doc setup may carry a STALE root redirect on gh-pages (e.g. lwt's
     [latest/manual/manual] leftover) that a "write only if missing" would keep
     forever. It is a generated artifact, never customised, so overwriting is
     safe. *)
  let idx = Filename.concat site "index.html" in
  write_file idx
    "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"/>\n<meta http-equiv=\"refresh\" content=\"0; url=latest/index.html\"/>\n<link rel=\"canonical\" href=\"latest/index.html\"/>\n<title>Documentation</title></head>\n<body></body>\n</html>\n";
  write_not_found ~root:site;
  (* GitHub Pages: serve the static odoc/wodoc site as-is. Without this, Pages runs
     Jekyll, which is slow on large API sites and skips underscore-prefixed odoc
     directories. Written once at the site root if missing. *)
  let nj = Filename.concat site ".nojekyll" in
  if not (Sys.file_exists nj) then write_file nj "";
  (* refresh the version manifest so the new version + [latest] target show up in
     every page's selector: no page of an older version needs rewriting. *)
  write_manifest ~root:site;
  Printf.eprintf "wodoc release: froze %s -> %s, latest -> %s\n" from version
    version
