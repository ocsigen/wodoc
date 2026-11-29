(* Link cross-PACKAGE "sibling" references that odoc left unresolved into
   RELATIVE links within one version's output.

   `dune build @doc` documents every sibling package into the same tree, but
   odoc only resolves references along dependency edges; a base library does not
   depend on its sibling packages, so a reference like [{!Lwt_react.S}] is left
   unresolved — rendered either as

     <span class="xref-unresolved" title="Lwt_react.S">S</span>

   or, for a bare [{!Ppx_lwt}], as a plain inline <code>Ppx_lwt</code> — even
   though that module IS built, in a sibling directory of the same version. We
   rewrite those into relative links to the sibling's subtree. References that
   are not rooted at a known sibling (Stdlib, internal/hidden modules, real
   deps) are left as text — exactly as odoc/ocamldoc leave them.

   This is the OCaml port of the per-project resolve-siblings.py scripts; the
   sibling table (top module -> path segments of that module's own directory,
   under the version root) is passed in as data, so one implementation serves
   every project. *)

let html_escape s =
  let b = Buffer.create (String.length s) in
  String.iter
    (fun c ->
       match c with
       | '&' -> Buffer.add_string b "&amp;"
       | '<' -> Buffer.add_string b "&lt;"
       | '>' -> Buffer.add_string b "&gt;"
       | '"' -> Buffer.add_string b "&quot;"
       | '\'' -> Buffer.add_string b "&#x27;"
       | c -> Buffer.add_char b c)
    s;
  Buffer.contents b

let kind_re =
  Str.regexp "^\\(val\\|type\\|module\\|exception\\|method\\|class\\)[ \t\n]+"

(* strip the characters '(' ')' ' ' from both ends, like Python's strip("() ") *)
let strip_parens s =
  let is_p c = c = '(' || c = ')' || c = ' ' in
  let n = String.length s in
  let i = ref 0 and j = ref (n - 1) in
  while !i < n && is_p s.[!i] do
    incr i
  done;
  while !j >= !i && is_p s.[!j] do
    decr j
  done;
  if !j < !i then "" else String.sub s !i (!j - !i + 1)

let is_lower c = c >= 'a' && c <= 'z'
let is_upper c = c >= 'A' && c <= 'Z'

(* Like [Str.global_substitute] but robust to the callback running its OWN [Str]
   matches: the next position is saved BEFORE calling [f], so [f] clobbering the
   global match state cannot derail the scan. [f] still reads the current match's
   groups, so it must read everything it needs before doing any other [Str] call
   (each callback below captures its groups on the first lines). *)
let global_sub re f s =
  let len = String.length s in
  let buf = Buffer.create len in
  let pos = ref 0 and continue = ref true in
  while !continue do
    match try Some (Str.search_forward re s !pos) with Not_found -> None with
    | None -> continue := false
    | Some start ->
        let e = Str.match_end () in
        Buffer.add_substring buf s !pos (start - !pos);
        Buffer.add_string buf (f s);
        if e > start
        then pos := e
        else (
          if start < len then Buffer.add_char buf s.[start];
          pos := start + 1);
        if !pos > len then continue := false
  done;
  if !pos <= len then Buffer.add_substring buf s !pos (len - !pos);
  Buffer.contents buf

(* The module directories and the in-page anchor of the reference components
   [rest] below a root module, for a reference of kind [kind] ("" if unknown):
   a value, a type or an exception is a member of its parent module's page,
   anchored after its kind; anything else is a module, a directory of its own.
   Without a kind, a lowercase last component is taken for a value. *)
let member_anchor kind rest =
  match List.rev rest with
  | [] -> [], ""
  | last :: rev_dirs -> (
      let member prefix = List.rev rev_dirs, "#" ^ prefix ^ "-" ^ last in
      match kind with
      | "val" | "method" -> member "val"
      | "type" -> member "type"
      | "exception" -> member "exception"
      | "" when String.length last > 0 && is_lower last.[0] -> member "val"
      | _ -> rest, "")

(* [link_for siblings base raw] is the relative URL for a qualified name rooted
   at a known sibling, or [None]. [raw] may carry a "val "/"type "/… kind
   prefix (from a value/type/… spec heading). *)
let link_for siblings base raw =
  let raw = String.trim raw in
  let kind, after =
    if Str.string_match kind_re raw 0
    then Str.matched_group 1 raw, Str.match_end ()
    else "", 0
  in
  let name = strip_parens (String.sub raw after (String.length raw - after)) in
  let toks = List.filter (fun t -> t <> "") (String.split_on_char '.' name) in
  match toks with
  | top :: rest when List.mem_assoc top siblings ->
      let base_segs = List.assoc top siblings in
      let dirs, anchor = member_anchor kind rest in
      let segs = base_segs @ dirs in
      Some (base ^ "/" ^ String.concat "/" segs ^ "/index.html" ^ anchor)
  | _ -> None

(* The kind sentinel {!Render} leaves right before a reference whose source
   named its kind ({!Preprocess}): odoc drops the kind from an unresolved
   reference, so this is the only place it survives. *)
let kind_mark = "\\(<!--wodoc-ref:\\([a-z]+\\)-->\\)?"

let strip_kind_marks s =
  Str.global_replace (Str.regexp "<!--wodoc-ref:[a-z]+-->") "" s

(* [raw] with the kind [mark] read from a sentinel, when it has none of its
   own. *)
let with_kind mark raw =
  if mark = "" || Str.string_match kind_re raw 0 then raw else mark ^ " " ^ raw

(* [<!--wodoc-ref:kind-->]<span class="xref-unresolved" [title="…"]>visible</span>.trailing.members *)
let span_re =
  Str.regexp
    (kind_mark
   ^ "<span class=\"xref-unresolved[^\"]*\"\\( title=\"\\([^\"]*\\)\"\\)?>\\([^<]*\\)</span>\\(\\(\\.[A-Za-z_][A-Za-z0-9_']*\\)*\\)"
    )

(* The kind, the reference and the label of the [span_re] match on [whole]. *)
let span_parts whole =
  let mark = try Str.matched_group 2 whole with Not_found -> "" in
  let title = try Str.matched_group 4 whole with Not_found -> "" in
  let visible = Str.matched_group 5 whole in
  let trailing = Str.matched_group 6 whole in
  let label = visible ^ trailing in
  let raw = String.trim (if title <> "" then title else label) in
  with_kind mark raw, label

let fix_spans siblings base s =
  global_sub span_re
    (fun whole ->
       (* capture groups before link_for runs its own Str matches *)
       let m0 = Str.matched_string whole in
       let raw, label = span_parts whole in
       match link_for siblings base raw with
       | Some url ->
           Printf.sprintf "<a href=\"%s\">%s</a>" url (html_escape label)
       | None -> m0)
    s

(* a bare unresolved ref renders as <code>Sib.path</code>; link only those
   rooted at a known sibling (so ordinary code spans are left alone). *)
let fix_codes siblings base s =
  let alt =
    String.concat "\\|" (List.map (fun (k, _) -> Str.quote k) siblings)
  in
  if alt = ""
  then s
  else
    let code_re =
      Str.regexp
        (Printf.sprintf
           "%s<code>\\(\\(%s\\)\\(\\.[A-Za-z_][A-Za-z0-9_']*\\)*\\)</code>"
           kind_mark alt)
    in
    global_sub code_re
      (fun whole ->
         let m0 = Str.matched_string whole in
         let mark = try Str.matched_group 2 whole with Not_found -> "" in
         let name = Str.matched_group 3 whole in
         match link_for siblings base (with_kind mark name) with
         | Some url ->
             Printf.sprintf "<a href=\"%s\"><code>%s</code></a>" url
               (html_escape name)
         | None -> m0)
      s

let process siblings base segment =
  fix_codes siblings base (fix_spans siblings base segment)

(* run [f] on every region OUTSIDE a <pre>…</pre> block (qualified names inside
   are example source, not references), splicing the <pre> blocks back verbatim *)
let outside_pre f s =
  let len = String.length s in
  let b = Buffer.create len in
  let i = ref 0 in
  let find sub from =
    let sl = String.length sub in
    let rec go j =
      if j + sl > len
      then None
      else if String.sub s j sl = sub
      then Some j
      else go (j + 1)
    in
    go from
  in
  let continue = ref true in
  while !continue do
    match find "<pre" !i with
    | None ->
        Buffer.add_string b (f (String.sub s !i (len - !i)));
        continue := false
    | Some p -> (
        Buffer.add_string b (f (String.sub s !i (p - !i)));
        match find "</pre>" p with
        | None ->
            (* no close: emit the rest verbatim, like a code block *)
            Buffer.add_substring b s p (len - p);
            continue := false
        | Some e ->
            let stop = e + String.length "</pre>" in
            Buffer.add_substring b s p (stop - p);
            i := stop)
  done;
  Buffer.contents b

let html ~siblings ~base s = outside_pre (process siblings base) s

(* ---- Cross-PROJECT references (resolve-deps.py) ----

   A page may reference another Ocsigen project. odoc(_driver --remap) renders a
   resolved dep as an absolute ocaml.org link; an unresolved one as an
   [xref-unresolved] span. For projects we host ourselves we rewrite both into
   RELATIVE links to that project's deployed docs. [hosted] maps a package to
   [(dir, layout, wrapper)]: [dir] is its directory under the shared root,
   [layout] how its libraries are laid out under [<dir>/latest/], [wrapper] its
   wrapping module (used to recognise a reference into the project).

   Three deployed layouts are supported (one per Ocsigen project family):
   - [Multilib]: one library per variant in [<dir>.<key>/] (eliom, toolkit,
     start);
   - [Root]: a single package whose modules sit directly at the version root
     (ocsigenserver, reactiveData);
   - [Subdir]: a multi-package project where each opam package keeps its own
     [<pkg>/] subdirectory (js_of_ocaml, tyxml, lwt). One [hosted] entry covers
     a whole family: a package whose name extends the entry key with a [-]/[_]
     separator (e.g. [js_of_ocaml-lwt] for key [js_of_ocaml]) matches it and
     deploys under its own [<pkg>/].
   In every layout, the module path below the library is odoc's, kept verbatim:
   a wrapped library deploys its modules under the wrapper
   ([Eliom/Content/Html/]). *)

type layout = Multilib | Root | Subdir

let layout_of_string = function
  | "true" | "multilib" -> Multilib
  | "subdir" -> Subdir
  | _ -> Root (* "false" | "root" *)

(* Find the hosted entry for an ocaml.org package [pkg]: an exact key first,
   then a [Subdir] family key that [pkg] extends with a [-]/[_] separator. *)
let find_hosted hosted pkg =
  match List.assoc_opt pkg hosted with
  | Some e -> Some e
  | None ->
      List.find_map
        (fun (key, ((_, layout, _) as e)) ->
           let k = String.length key in
           if
             layout = Subdir
             && String.length pkg > k
             && String.sub pkg 0 k = key
             && (pkg.[k] = '-' || pkg.[k] = '_')
           then Some e
           else None)
        hosted

(* A [Multilib] project deploys one library per variant ([eliom.server],
   [eliom.client]) and no variant-less tree, so the variant is part of the
   target page's real address. A page with no variant of its own -- a manual
   page, or any page of a project without [(variants)] -- links to the server
   library: that is the variant the Ocsigen manuals describe. *)
let dep_base relroot version side dir layout pkg =
  let b = relroot ^ "/" ^ dir ^ "/" ^ version dir in
  let side = if side = "" then "server" else side in
  match layout with
  | Multilib -> b ^ "/" ^ dir ^ "." ^ side
  | Root -> b
  | Subdir -> b ^ "/" ^ pkg

(* The deployed manual-page URL for a hosted project. Manual pages sit at the
   version root for [Multilib] and [Root] projects (their odoc pages deploy
   flat, e.g. [eliom/latest/intro.html], [ocsigenserver/latest/config.html]),
   and under [<pkg>/] for [Subdir] projects whose nested layout is kept
   (e.g. [tyxml/latest/tyxml/index.html]). [page] is the page path relative to
   that location (e.g. ["config.html"], ["server-state.html#scopes"] or, in a
   subdirectory of the manual, ["workflow/mobile.html"]). *)
let hosted_page_url relroot version dir layout pkg page =
  let prefix =
    match layout with Multilib | Root -> "" | Subdir -> pkg ^ "/"
  in
  Printf.sprintf "%s/%s/%s/%s%s" relroot dir (version dir) prefix page

(* the start of a package's documentation on ocaml.org: groups 1 and 2 are the
   package and its version *)
let ocaml_org_doc = "https://ocaml\\.org/p/\\([^/\"]+\\)/\\([^/\"]+\\)/doc/"
let resolved_re = Str.regexp ("href=\"" ^ ocaml_org_doc ^ "\\([^\"]+\\)\"")

let fix_resolved hosted relroot version side s =
  global_sub resolved_re
    (fun whole ->
       let m0 = Str.matched_string whole in
       let pkg = Str.matched_group 1 whole in
       let path = Str.matched_group 3 whole in
       match find_hosted hosted pkg with
       | Some (dir, layout, _) when not (String.starts_with ~prefix:"src/" path)
         ->
           (* A module page is [<Mod>/…/index.html]: always nested, and
              capitalised because odoc_driver's remap drops the library
              directory, so the path starts with the compilation unit. A
              manual page is [<name>.html], or [<dir>/<name>.html] in a
              subdirectory of the manual, whose names are taken to start
              lowercase. They deploy differently. *)
           let url =
             if String.contains path '/' && is_upper path.[0]
             then dep_base relroot version side dir layout pkg ^ "/" ^ path
             else hosted_page_url relroot version dir layout pkg path
           in
           Printf.sprintf "href=\"%s\"" url
       | _ -> m0)
    s

(* A cross-package PAGE reference [{!/pkg/page-x}] that odoc could not resolve
   renders as an [xref-unresolved] span titled ["/pkg/path"] (leading '/', the
   "page-" prefix dropped, '/'-separated sub-pages, an optional ".section"
   anchor on the last segment). Map it to the hosted project's deployed page. *)
let page_link hosted relroot version raw =
  match String.split_on_char '/' raw with
  | "" :: pkg :: (_ :: _ as rest) -> (
    match find_hosted hosted pkg with
    | None -> None
    | Some (dir, layout, _) ->
        let path = String.concat "/" rest in
        let file, anchor =
          match String.rindex_opt path '.' with
          | Some i ->
              ( String.sub path 0 i
              , "#" ^ String.sub path (i + 1) (String.length path - i - 1) )
          | None -> path, ""
        in
        Some
          (hosted_page_url relroot version dir layout pkg
             (file ^ ".html" ^ anchor)))
  | _ -> None

(* The root module a package exposes, by the dune convention that turns the
   package name into a module name: [js_of_ocaml-tyxml] -> [Js_of_ocaml_tyxml].
   Going the other way is ambiguous (jsoo names its sub-packages with dashes, lwt
   with underscores), so a sub-package a doc references has to be listed in
   [(hosted ..)] itself. *)
let module_name_of_pkg pkg =
  String.capitalize_ascii
    (String.map
       (fun c -> if c = '-' then '_' else c)
       (String.lowercase_ascii pkg))

(* A path component of two characters or more named in all caps is, by OCaml
   convention, a module TYPE, and odoc deploys those under [module-type-<NAME>/].
   The reference title odoc leaves in an unresolved span states a kind for the
   LAST component only, so that naming convention is the only signal available
   for the ones in between. One-letter names are genuinely ambiguous
   ([Eliom_content.Html.D] is a module, [Html_sigs.T] a module type) and are
   taken for modules, the common case in a manual reference. *)
let is_module_type_name c =
  String.length c > 1
  && String.for_all (fun ch -> not (is_lower ch)) c
  && String.exists (fun ch -> ch >= 'A' && ch <= 'Z') c

let url_component c = if is_module_type_name c then "module-type-" ^ c else c

(* The deployed URL of module [modhead] of hosted project [pkg]. [rest] holds the
   reference components below it: nested modules, plus a trailing value, type or
   exception which becomes an anchor instead of a directory. *)
let module_url hosted relroot version side pkg kind modhead rest =
  let dirs, anchor = member_anchor kind rest in
  let dir, layout, _ = List.assoc pkg hosted in
  dep_base relroot version side dir layout pkg
  ^ "/" ^ url_component modhead
  ^ String.concat "" (List.map (fun d -> "/" ^ url_component d) dirs)
  ^ "/index.html" ^ anchor

(* Which hosted project a module reference rooted at [head] belongs to: through
   the project's wrapper module ([Eliom.Registration]) or a module named after it
   ([Eliom_content], a name from before the project was wrapped: its link is
   kept flat, and only the separate [requalify-xrefs] pass repairs it on a
   current tree), or through its own root module for a project that declares no
   wrapper ([Js_of_ocaml.Js], [Lwt.bind]). [None] for a dependency we do not
   host, whose reference is left as text. *)
let hosted_head hosted head =
  match
    List.find_opt
      (fun (_, (_, _, w)) ->
         w <> "" && (head = w || String.starts_with ~prefix:(w ^ "_") head))
      hosted
  with
  | Some (pkg, _) -> Some pkg
  | None ->
      Option.map fst
        (List.find_opt (fun (pkg, _) -> module_name_of_pkg pkg = head) hosted)

let fix_dep_spans hosted relroot version side self s =
  global_sub span_re
    (fun whole ->
       let m0 = Str.matched_string whole in
       let raw, label = span_parts whole in
       match page_link hosted relroot version raw with
       | Some url ->
           Printf.sprintf "<a href=\"%s\">%s</a>" url (html_escape label)
       | None -> (
           let kind, after =
             if Str.string_match kind_re raw 0
             then Str.matched_group 1 raw, Str.match_end ()
             else "", 0
           in
           let name =
             strip_parens (String.sub raw after (String.length raw - after))
           in
           let toks =
             List.filter (fun t -> t <> "") (String.split_on_char '.' name)
           in
           match toks with
           | [] -> m0
           | head :: tl -> (
             match hosted_head hosted head with
             | None -> m0 (* dep we do not host: leave as text *)
             | Some pkg when pkg = self -> m0 (* self ref: keep text *)
             | Some pkg ->
                 Printf.sprintf "<a href=\"%s\">%s</a>"
                   (module_url hosted relroot version side pkg kind head tl)
                   (html_escape label))))
    s

(* Is this unresolved reference a defect of OUR documentation, as opposed to one
   into a dependency we do not host, whose spans are expected and unfixable here?
   Ours are:
   - a cross-project page reference (a leading '/'): if its package is missing
     from the table, the table is what is wrong;
   - a lowercase head on a MANUAL page: a page or section of this project that
     leads nowhere ([server-services.scope]). On an API page, only one naming a
     manual page of this build ([page-"ppx"] referenced from another package):
     otherwise it names a value or type of a signature odoc could not reach,
     typically one the standard library's functors document ([key], [elt] in an
     applied [Map.Make]), which is not ours to fix;
   - a module reference into a project the tables cover, EXCEPT this project's
     own: a reference to a module it does not publish is deliberately left as
     text, not a defect to report on every build. *)
let is_ours ~hosted ~siblings ~self ~in_api ~pages raw =
  let raw = String.trim raw in
  let after_kind =
    if Str.string_match kind_re raw 0
    then String.sub raw (Str.match_end ()) (String.length raw - Str.match_end ())
    else raw
  in
  let name = strip_parens after_kind in
  match String.split_on_char '.' name with
  | [] -> false
  | head :: _ when head = "" -> String.length name > 1 (* a leading '/' *)
  | head :: _ when is_lower head.[0] -> (not in_api) || List.mem head pages
  | head :: _ -> (
    match hosted_head hosted head with
    | Some pkg -> pkg <> self
    | None -> List.mem_assoc head siblings)

let deps ~hosted ~relroot ~version ~side ~self s =
  fix_dep_spans hosted relroot version side self
    (fix_resolved hosted relroot version side s)

(* ---- Cross-package links in the Markdown twins ----

   odoc's Markdown backend takes no remap: a reference into another package is
   a link relative to odoc's own output tree, where every package is a
   directory ([<pkg>/<lib>/<Mod-Sub>.md] for a module, [<pkg>/<page>.md] for a
   manual page). The site deploys only this project's packages, and moves them
   ({!Build}'s manual-root strip), so such a link leads nowhere. [markdown]
   gives it the target {!deps} gives the same reference in the HTML: the
   hosted project's deployed page (its Markdown twin here), else the package's
   documentation on ocaml.org. *)

let ocaml_org_re = Str.regexp ocaml_org_doc

let ocaml_org_versions page =
  let rec scan from acc =
    match Str.search_forward ocaml_org_re page from with
    | exception Not_found -> acc
    | _ ->
        let pkg = Str.matched_group 1 page and ver = Str.matched_group 2 page in
        let acc = if List.mem_assoc pkg acc then acc else (pkg, ver) :: acc in
        scan (Str.match_end ()) acc
  in
  scan 0 []

(* the segments of a '/'-separated path once "." and ".." are applied, with the
   number of ".." that climbed above its start *)
let normalize segs =
  let ups, rev =
    List.fold_left
      (fun (ups, rev) seg ->
         match seg, rev with
         | ("" | "."), _ -> ups, rev
         | "..", _ :: t -> ups, t
         | "..", [] -> ups + 1, []
         | s, _ -> ups, s :: rev)
      (0, []) segs
  in
  ups, List.rev rev

let dir_segs path =
  match List.rev (String.split_on_char '/' path) with
  | _ :: rev_dir -> List.rev rev_dir
  | [] -> []

(* odoc's Markdown backend names a module page by its path, '-'-separated
   ([Stdlib-Map-Make.md], [M-module-type-S.md], [F-argument-1-X.md]), where the
   HTML backend nests it ([Stdlib/Map/Make/index.html]). Module names hold no
   '-', so the kind prefixes are the only multi-token components. *)
let nested_of_flat flat =
  let rec go = function
    | "module" :: "type" :: n :: t -> ("module-type-" ^ n) :: go t
    | "class" :: "type" :: n :: t -> ("class-type-" ^ n) :: go t
    | "class" :: n :: t -> ("class-" ^ n) :: go t
    | "argument" :: k :: n :: t -> ("argument-" ^ k ^ "-" ^ n) :: go t
    | s :: t -> s :: go t
    | [] -> []
  in
  go (String.split_on_char '-' flat)

(* [dirs @ [last]] split back into [dirs] and [last] *)
let rec split_last x = function
  | [] -> [], x
  | y :: t ->
      let dirs, last = split_last y t in
      x :: dirs, last

(* The link to page [file] (ending in .md), in directory [dirs] of package
   [pkg], which this build does not document. A module page sits under its
   library's directory, which every deployed layout but [Multilib] drops, as
   {!dep_base} does for the HTML; ocaml.org keeps it in its canonical URLs. *)
let foreign_link ~hosted ~versions ~version ~relroot pkg dirs file anchor =
  let is_module = file <> "" && is_upper file.[0] in
  match find_hosted hosted pkg with
  | Some (dir, layout, _) ->
      let path =
        match layout, is_module with
        | Multilib, _ | Root, false -> dirs @ [file]
        | Root, true -> [file]
        | Subdir, true -> [pkg; file]
        | Subdir, false -> (pkg :: dirs) @ [file]
      in
      Printf.sprintf "%s/%s/%s/%s%s" relroot dir (version dir)
        (String.concat "/" path) anchor
  | None ->
      let ver = Option.value ~default:"latest" (List.assoc_opt pkg versions) in
      let name = Filename.remove_extension file in
      let page =
        if is_module
        then String.concat "/" (dirs @ nested_of_flat name) ^ "/index.html"
        else String.concat "/" (dirs @ [name]) ^ ".html"
      in
      Printf.sprintf "https://ocaml.org/p/%s/%s/doc/%s%s" pkg ver page anchor

(* [](target)]: the destination of an inline Markdown link or image. odoc
   escapes the parentheses of an operator's anchor ([#val-\(>>=\)]), so a
   backslash escape is part of it. *)
let md_link_re = Str.regexp "](\\(\\([^() \t\n\\\\]\\|\\\\.\\)*\\))"

let markdown ~hosted ~versions ~version ~own ~deployed ~base ~src ~out page =
  let relink target =
    let path, anchor =
      match String.index_opt target '#' with
      | Some i ->
          String.sub target 0 i, String.sub target i (String.length target - i)
      | None -> target, ""
    in
    if path = "" || path.[0] = '/' || String.contains path ':'
    then target
    else
      match normalize (dir_segs src @ String.split_on_char '/' path) with
      | 0, (pkg :: r :: rest as t) ->
          if List.mem pkg own
          then
            let dst = deployed (String.concat "/" t) in
            let reached =
              normalize (dir_segs out @ String.split_on_char '/' path)
            in
            if reached = (0, String.split_on_char '/' dst)
            then target
            else base ^ "/" ^ dst ^ anchor
          else
            let dirs, file = split_last r rest in
            foreign_link ~hosted ~versions ~version ~relroot:(base ^ "/../..")
              pkg dirs file anchor
      | _ -> target
  in
  let relink_line l =
    global_sub md_link_re
      (fun s ->
         let target = Str.matched_group 1 s in
         "](" ^ relink target ^ ")")
      l
  in
  (* a fenced code block is example source: its lines are left alone *)
  let _, lines =
    List.fold_left
      (fun (in_code, acc) l ->
         if String.starts_with ~prefix:"```" (String.trim l)
         then not in_code, l :: acc
         else if in_code
         then in_code, l :: acc
         else in_code, relink_line l :: acc)
      (false, [])
      (String.split_on_char '\n' page)
  in
  String.concat "\n" (List.rev lines)

(* --- requalify cross-project links to wrapped libraries (post-pass) ---
   A link can name a wrapped library's module by a FLAT path (e.g.
   [Eliom_content]): odoc_driver --remap emits one when the doc was built against
   a release from before the library was wrapped, and [deps] keeps it. The
   current release deploys that module UNDER its wrapper: [Eliom/Content] for a
   renamed module, or [Eliom/Eliom_react] for one that kept its name. The
   mapping is therefore not uniform, so we PROBE: for a flat top segment
   [<W>_<x>] right after a wrapped project's [<dir>.<lib>/], try [<W>/<Cap x>]
   then [<W>/<W>_<x>] and keep the one whose target [exists]. *)
let cap s =
  if s = ""
  then s
  else
    String.make 1 (Char.uppercase_ascii s.[0])
    ^ String.sub s 1 (String.length s - 1)

let requalify_url ~wrapped ~exists url =
  List.fold_left
    (fun url (dir, wrapper) ->
       (* the flat module sits right after either a multi-library segment
          ([<dir>.<lib>/], eliom/toolkit) or a version segment of a
          single-package manual-root project ([<dir>/<version>/], ocsigenserver). *)
       let res =
         [ Printf.sprintf "\\(/%s\\.[a-z_]+/\\)%s_\\([A-Za-z0-9_]+\\)"
             (Str.quote dir) (Str.quote wrapper)
         ; Printf.sprintf "\\(/%s/[^/]+/\\)%s_\\([A-Za-z0-9_]+\\)"
             (Str.quote dir) (Str.quote wrapper) ]
       in
       let try_re re =
         match Str.search_forward (Str.regexp re) url 0 with
         | exception Not_found -> None
         | _ ->
             let lib = Str.matched_group 1 url
             and rest = Str.matched_group 2 url in
             let b = Str.match_beginning () and e = Str.match_end () in
             let mk seg =
               String.sub url 0 b ^ lib ^ wrapper ^ "/" ^ seg
               ^ String.sub url e (String.length url - e)
             in
             let c1 = mk (cap rest) and c2 = mk (wrapper ^ "_" ^ rest) in
             if exists c1 then Some c1 else if exists c2 then Some c2 else None
       in
       match List.find_map try_re res with Some u -> u | None -> url)
    url wrapped

(* A cross-project link that omits the version segment ([../../eliom/page.html]
   instead of [../../eliom/latest/page.html]): insert [latest/] after the project
   segment (the first one past any [../] / leading [/]). [None] if there is no
   such segment or it is already a version. *)
let latest_insert url =
  let re =
    Str.regexp "^\\(\\(\\.\\./\\)*\\|/\\)\\([A-Za-z][A-Za-z0-9_-]*\\)/\\(.+\\)$"
  in
  if Str.string_match re url 0
  then
    let pre = Str.matched_group 1 url
    and proj = Str.matched_group 3 url
    and rest = Str.matched_group 4 url in
    if String.length rest >= 7 && String.sub rest 0 7 = "latest/"
    then None
    else Some (pre ^ proj ^ "/latest/" ^ rest)
  else None

(* [requalify ~wrapped ~exists page] repairs BROKEN cross-project links in every
   href/src of [page] by probing: a link that already resolves is left as is;
   otherwise try the wrapped flat→qualified rewrite, then a missing-[latest/]
   version-segment insertion, keeping the first candidate that [exists]. *)
let requalify ~wrapped ~exists page =
  let re = Str.regexp "\\(href\\|src\\)=\"\\([^\"]*\\)\"" in
  global_sub re
    (fun s ->
       let attr = Str.matched_group 1 s and url = Str.matched_group 2 s in
       let fixed =
         if url = "" || exists url
         then url
         else
           let w = requalify_url ~wrapped ~exists url in
           if w <> url && exists w
           then w
           else
             match latest_insert url with Some v when exists v -> v | _ -> url
       in
       Printf.sprintf "%s=\"%s\"" attr fixed)
    page
