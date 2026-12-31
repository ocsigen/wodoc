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

(* [raw] split into its kind prefix ("" if it has none) and its path *)
let split_kind raw =
  let raw = String.trim raw in
  if Str.string_match kind_re raw 0
  then
    let kind = Str.matched_group 1 raw and after = Str.match_end () in
    kind, String.trim (String.sub raw after (String.length raw - after))
  else "", raw

(* The components of a dotted path. An operator is one component, whose dots
   separate nothing ([M.(+.)]); odoc prints it in two pairs of parentheses when
   the source tagged it ([{!M.val-(>>=)}]), and anchors it with one. *)
let components path =
  let split s = List.filter (( <> ) "") (String.split_on_char '.' s) in
  let rec operator s =
    if String.starts_with ~prefix:"((" s && String.ends_with ~suffix:"))" s
    then operator (String.sub s 1 (String.length s - 2))
    else s
  in
  match String.index_opt path '(' with
  | None -> split path
  | Some i ->
      split (String.sub path 0 i)
      @ [operator (String.sub path i (String.length path - i))]

let is_lower c = c >= 'a' && c <= 'z'
let is_upper c = c >= 'A' && c <= 'Z'

(* Like [Str.global_substitute] but robust to the callback running its OWN [Str]
   matches: the scan keeps no state in [Str], so [f] clobbering the global match
   state cannot derail it. [f] still reads the current match's groups, so it must
   read everything it needs before doing any other [Str] call (each callback
   below captures its groups on the first lines). [f] returns the replacement and
   the index just past the text it replaces, at least the end of the match. *)
let substitute re f s =
  let len = String.length s in
  let buf = Buffer.create len in
  let pos = ref 0 and continue = ref true in
  while !continue do
    match try Some (Str.search_forward re s !pos) with Not_found -> None with
    | None -> continue := false
    | Some start ->
        Buffer.add_substring buf s !pos (start - !pos);
        let text, e = f s in
        Buffer.add_string buf text;
        if e > start
        then pos := e
        else (
          if start < len then Buffer.add_char buf s.[start];
          pos := start + 1);
        if !pos > len then continue := false
  done;
  if !pos <= len then Buffer.add_substring buf s !pos (len - !pos);
  Buffer.contents buf

(* [substitute] for a callback that replaces the match itself *)
let global_sub re f =
  substitute re (fun s ->
    let e = Str.match_end () in
    f s, e)

(* The module directories and the in-page anchor of the reference components
   [rest] below a root module, for a reference of kind [kind] ("" if unknown):
   a value, a type or an exception is a member of its parent module's page,
   anchored after its kind; anything else is a module, a directory of its own.
   Without a kind (a reference in prose whose source did not name it), a last
   component that does not start with an uppercase letter is taken for a
   value. Before the last one, such a component is not a module but a type, and
   what follows its constructor or field, anchored after it ([#type-t.A]). *)
let member_anchor kind rest =
  let rec go rev_dirs = function
    | [] -> List.rev rev_dirs, ""
    | [last] -> (
        let member prefix = List.rev rev_dirs, "#" ^ prefix ^ "-" ^ last in
        match kind with
        | "val" | "method" -> member "val"
        | "type" -> member "type"
        | "exception" -> member "exception"
        | "" when not (is_upper last.[0]) -> member "val"
        | _ -> List.rev (last :: rev_dirs), "")
    | dir :: rest when is_upper dir.[0] -> go (dir :: rev_dirs) rest
    | members -> List.rev rev_dirs, "#type-" ^ String.concat "." members
  in
  go [] rest

(* the relative URL of [path], of kind [kind], when it is rooted at a known
   sibling *)
let sibling_url siblings base kind path =
  match components path with
  | top :: rest when List.mem_assoc top siblings ->
      let base_segs = List.assoc top siblings in
      let dirs, anchor = member_anchor kind rest in
      let segs = base_segs @ dirs in
      Some (base ^ "/" ^ String.concat "/" segs ^ "/index.html" ^ anchor)
  | _ -> None

(* A path that names a library or a package ([/eliom.client/Eliom.Client],
   [/eliom/intro]) split into that name and the rest *)
let split_root path =
  if not (String.starts_with ~prefix:"/" path)
  then None
  else
    match String.index_from_opt path 1 '/' with
    | Some i when i > 1 && i + 1 < String.length path ->
        Some
          ( String.sub path 1 (i - 1)
          , String.sub path (i + 1) (String.length path - i - 1) )
    | _ -> None

(* ---- Unresolved references in odoc's HTML ---- *)

(* The sentinel {!Render} leaves right before a reference whose source says more
   than odoc's HTML does ({!Preprocess}): the kind of its target, which odoc drops
   from an unresolved reference, and the library it names, which odoc_driver
   drops from the address of a resolved one. Both are optional: before a
   [<code>], the sentinel alone tells a reference from inline code. *)
let mark_content = "\\([a-z]*\\)\\( ?/\\([A-Za-z0-9_.-]+\\)\\)?"

let is_ref_mark s =
  Str.string_match (Str.regexp mark_content) s 0
  && Str.match_end () = String.length s

(* groups 1 to 4: the sentinel, its kind, and (in 4) its library *)
let optional_mark = "\\(<!--wodoc-ref:" ^ mark_content ^ "-->\\)?"

let strip_ref_marks s =
  Str.global_replace (Str.regexp "<!--wodoc-ref:[^>]*-->") "" s

let group n s = try Str.matched_group n s with Not_found -> ""

(* The kind of [path], which odoc could not resolve in code. odoc gives a
   [title] to the span of an unresolved reference with a label (one without a
   label renders as bare [<code>]), and none to an unresolved path in a
   signature or a type expression, where a lowercase last component never names
   a value: it is a type, or more rarely a class, a class type or a lowercase
   module type, whose page or anchor [#type-] misses (it lands on the parent
   module's page). A type name may start with ['_']. Text that is not an OCaml
   path (such as the default alt text [./foo.png] of an unresolved media
   element, also without a title) gets no kind. *)
let path_kind path =
  let path_char c =
    is_lower c || is_upper c
    || (c >= '0' && c <= '9')
    || String.contains "_'." c
  in
  let last =
    match String.rindex_opt path '.' with
    | Some i -> String.sub path (i + 1) (String.length path - i - 1)
    | None -> path
  in
  if String.for_all path_char path && last <> "" && not (is_upper last.[0])
  then "type"
  else ""

type shape =
  | Path  (** a span: a reference with a label, or a path in a signature *)
  | Bare  (** a [<code>] after a sentinel: a reference without a label *)
  | Code  (** any other [<code>], inline code as far as wodoc can tell *)

type unresolved =
  { shape : shape
  ; kind : string (* "" if unknown *)
  ; path : string (* as odoc prints it, without the library *)
  ; library : string option (* the one the reference names *)
  ; label : string (* what the page shows, as HTML *)
  ; attributes : string (* those the [@] directive gives it, as HTML *)
  ; stop : int (* the index just past it in the page *) }

(* The library that the reference [path] names, and the path below it. odoc prints
   alike a module below a library ([/lwt/Lwt]) and a page of a package
   ([/lwt/README]). In an [.mld], the sentinel gives the library [mark] of the
   first one, which {!Render} takes out of the text. In an [.mli], only a dot
   tells: no package has one in its name. *)
let split_reference mark path =
  match split_root path with
  | Some (lib, path) when lib = mark || String.contains lib '.' ->
      Some lib, path
  | None when mark <> "" -> Some mark, path
  | _ -> None, path

(* the start or the end of a link, the start of a [<pre>] block, or where an
   unresolved reference may start: the groups of [optional_mark], then 5: the
   tag, 6, 8 and 9: the classes odoc does not put, the title and the other
   attributes of a span, 10: the attributes of a [<code>] *)
let unresolved_re =
  Str.regexp
    ("</?a[ \t\n>]\\|<pre[ \t\n>]\\|" ^ optional_mark
   ^ "<\\(span class=\"xref-unresolved\\([^\"]*\\)\"\\( title=\"\\([^\"]*\\)\"\\)?\\([^>]*\\)\\|code\\([ \t\n][^>]*\\)?\\)>"
    )

(* The index of the [</span>] that closes a span whose content starts at [i]:
   the label of a reference can hold any inline markup, spans included. *)
let closing_span =
  let tag = Str.regexp "<\\(/?\\)span[ \t\n>]" in
  fun s i ->
    let rec go depth i =
      match Str.search_forward tag s i with
      | exception Not_found -> None
      | p ->
          let next = Str.match_end () in
          if Str.matched_group 1 s = ""
          then go (depth + 1) next
          else if depth = 0
          then Some p
          else go (depth - 1) next
    in
    go 0 i

let code_text = Str.regexp "\\([^<]*\\)</code>"
let trailing_members = Str.regexp "\\(\\.[A-Za-z_][A-Za-z0-9_']*\\)*"

(* The reference at the current match of [unresolved_re] in [s], if it is one.
   In a signature, odoc puts only the head of a path in the span, and the
   members that follow are plain text: they belong to the reference. *)
let unresolved_at s =
  let start = Str.match_end () in
  let marked = group 1 s <> "" and mark = group 2 s and lib = group 4 s in
  let title = String.trim (group 8 s) and attributes = group 10 s in
  let classes = String.trim (group 6 s) and others = group 9 s in
  if String.starts_with ~prefix:"code" (group 5 s)
  then
    (* the [@] directive can style a reference: its [<code>] has attributes *)
    if (marked || attributes = "") && Str.string_match code_text s start
    then
      let text = Str.matched_group 1 s and stop = Str.match_end () in
      let label = "<code>" ^ text ^ "</code>" in
      if marked
      then
        let own_kind, path = split_kind text in
        let kind = if own_kind <> "" then own_kind else mark in
        let library, path = split_reference lib path in
        Some {shape = Bare; kind; path; library; label; attributes; stop}
      else
        Some
          { shape = Code
          ; kind = ""
          ; path = text
          ; library = None
          ; label
          ; attributes
          ; stop }
    else None
  else
    Option.map
      (fun close ->
         let after = close + String.length "</span>" in
         let trailing =
           if Str.string_match trailing_members s after
           then Str.matched_string s
           else ""
         in
         let label = String.sub s start (close - start) ^ trailing in
         let own_kind, path =
           split_kind (if title <> "" then title else label)
         in
         let kind =
           if own_kind <> ""
           then own_kind
           else if mark = "" && title = ""
           then path_kind path
           else mark
         in
         let library, path = split_reference lib path in
         let stop = after + String.length trailing in
         let attributes =
           (if classes = "" then "" else Printf.sprintf " class=\"%s\"" classes)
           ^ others
         in
         {shape = Path; kind; path; library; label; attributes; stop})
      (closing_span s start)

type token =
  | Reference of unresolved
  | Link_start
  | Link_end
  | Verbatim of int  (** nothing to link up to this index *)

(* What the current match of [unresolved_re] in [s] starts. A [<pre>] block is
   verbatim as a whole: the names inside are example source, not references. *)
let token_at =
  let pre_end = Str.regexp_string "</pre>" in
  fun s ->
    let text = Str.matched_string s and stop = Str.match_end () in
    if String.starts_with ~prefix:"<a" text
    then Link_start
    else if String.starts_with ~prefix:"</a" text
    then Link_end
    else if String.starts_with ~prefix:"<pre" text
    then
      match Str.search_forward pre_end s stop with
      | _ -> Verbatim (Str.match_end ())
      | exception Not_found -> Verbatim (String.length s)
    else
      match unresolved_at s with Some r -> Reference r | None -> Verbatim stop

(* [s] where each unresolved reference to which [url] gives an address is a
   link. HTML does not nest links: in the label of one, such a reference is
   replaced by what it shows. *)
let link_unresolved url s =
  let in_link = ref false in
  substitute unresolved_re
    (fun s ->
       let start = Str.match_beginning () and tag_end = Str.match_end () in
       let verbatim stop = String.sub s start (stop - start), stop in
       match token_at s with
       | Link_start ->
           in_link := true;
           verbatim tag_end
       | Link_end ->
           in_link := false;
           verbatim tag_end
       | Verbatim stop -> verbatim stop
       | Reference r -> (
         match url r with
         | None -> verbatim tag_end
         | Some _ when !in_link ->
             ( (if r.attributes = ""
                then r.label
                else Printf.sprintf "<span%s>%s</span>" r.attributes r.label)
             , r.stop )
         | Some url ->
             ( Printf.sprintf "<a href=\"%s\"%s>%s</a>" url r.attributes r.label
             , r.stop )))
    s

(* A list of modules shows a copy of each one's synopsis, and odoc does not
   resolve the references in the copy: the module's own page does. *)
let without_synopses =
  let synopsis = Str.regexp_string "<span class=\"synopsis\">" in
  substitute synopsis (fun s ->
    let start = Str.match_end () in
    match closing_span s start with
    | Some close -> "", close + String.length "</span>"
    | None -> "", start)

let unresolved page =
  let page = without_synopses page in
  let rec go acc i =
    match Str.search_forward unresolved_re page i with
    | exception Not_found -> List.rev acc
    | _ -> (
        let tag_end = Str.match_end () in
        match token_at page with
        | Reference {shape = Path | Bare; path; library; stop; _}
          when path <> "" ->
            let printed =
              match library with
              | Some lib -> "/" ^ lib ^ "/" ^ path
              | None -> path
            in
            go (printed :: acc) stop
        | Verbatim stop -> go acc stop
        | Reference _ | Link_start | Link_end -> go acc tag_end)
  in
  go [] 0

let ocaml_path =
  Str.regexp "[A-Z][A-Za-z0-9_']*\\(\\.[A-Za-z_][A-Za-z0-9_']*\\)*"

(* A bare unresolved reference in an [.mli] renders as [<code>Sib.path</code>],
   with no sentinel to tell it from inline code: here, unlike in {!deps}, any
   path rooted at a known sibling is taken for one. *)
let html ~siblings ~base =
  link_unresolved (fun r ->
    let is_reference =
      match r.shape with
      | Path | Bare -> true
      | Code ->
          Str.string_match ocaml_path r.path 0
          && Str.match_end () = String.length r.path
    in
    if is_reference then sibling_url siblings base r.kind r.path else None)

(* ---- Cross-PROJECT references (resolve-deps.py) ----

   A page may reference another Ocsigen project. odoc(_driver --remap) renders a
   resolved dep as an absolute ocaml.org link; an unresolved one as an
   [xref-unresolved] span or, without a label, as bare [<code>]. For projects we host ourselves we rewrite both into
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

(* groups 1 to 5: [optional_mark] and the start of the tag it precedes; 6 to 8:
   the package, its version and the path *)
let resolved_re =
  Str.regexp
    ("\\(" ^ optional_mark ^ "<a \\)?href=\"" ^ ocaml_org_doc ^ "\\([^\"]+\\)\"")

(* A library name split into its package and the rest: [eliom.client] is
   [("eliom", "client")], [lwt] is [("lwt", "")]. *)
let split_library lib =
  match String.index_opt lib '.' with
  | Some i ->
      String.sub lib 0 i, String.sub lib (i + 1) (String.length lib - i - 1)
  | None -> lib, ""

let fix_resolved hosted relroot version side s =
  global_sub resolved_re
    (fun whole ->
       let m0 = Str.matched_string whole in
       let tag = if group 1 whole = "" then "" else "<a " in
       let lib = group 5 whole in
       let pkg = Str.matched_group 6 whole in
       let path = Str.matched_group 8 whole in
       (* odoc_driver's remap drops the library directory from the address, so
          the library the source names is only known from the sentinel *)
       let side =
         match split_library lib with
         | p, key when p = pkg && key <> "" -> key
         | _ -> side
       in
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
           Printf.sprintf "%shref=\"%s\"" tag url
       | _ -> m0)
    s

(* The path of a page and the anchor of the section it ends with, if any:
   [guide/intro.scope] is [("guide/intro", "#scope")]. *)
let split_section path =
  match String.rindex_opt path '.' with
  | Some i ->
      ( String.sub path 0 i
      , "#" ^ String.sub path (i + 1) (String.length path - i - 1) )
  | None -> path, ""

(* A cross-package PAGE reference [{!/pkg/page-x}] that odoc could not resolve
   renders as ["/pkg/path"] (leading '/', the
   "page-" prefix dropped, '/'-separated sub-pages, an optional ".section"
   anchor on the last segment). Map it to the hosted project's deployed page. *)
let page_link hosted relroot version raw =
  match String.split_on_char '/' raw with
  | "" :: pkg :: (_ :: _ as rest) -> (
    match find_hosted hosted pkg with
    | None -> None
    | Some (dir, layout, _) ->
        let file, anchor = split_section (String.concat "/" rest) in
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

(* The deployed URL of module [modhead] of package [pkg], hosted in [dir] with
   [layout]. [rest] holds the reference components below it: nested modules, plus
   a trailing value, type or exception which becomes an anchor instead of a
   directory. *)
let module_url relroot version side pkg (dir, layout, _) kind modhead rest =
  let dirs, anchor = member_anchor kind rest in
  dep_base relroot version side dir layout pkg
  ^ "/" ^ url_component modhead
  ^ String.concat "" (List.map (fun d -> "/" ^ url_component d) dirs)
  ^ "/index.html" ^ anchor

(* Which hosted project a module reference rooted at [head] belongs to: through
   the project's wrapper module ([Eliom.Registration]) or a module named after it
   ([Eliom_content], a name from before the project was wrapped, whose link
   stays flat: a manual that uses such names links to a release from before
   the wrapper, with [wodoc build --dep-version]), or through its own root
   module for a project that declares no wrapper ([Js_of_ocaml.Js],
   [Lwt.bind]). [None] for a dependency we do not host, whose reference is
   left as text. *)
let hosted_head hosted head =
  match
    List.find_opt
      (fun (_, (_, _, w)) ->
         w <> "" && (head = w || String.starts_with ~prefix:(w ^ "_") head))
      hosted
  with
  | Some _ as found -> found
  | None -> List.find_opt (fun (pkg, _) -> module_name_of_pkg pkg = head) hosted

(* The URL of the unresolved reference [r] into a hosted project. [None] for
   inline code, a dependency we do not host, or a module of this project
   ([self]): all stay as text. *)
let dep_url hosted relroot version side self r =
  let module_link pkg entry side =
    match components r.path with
    | head :: rest when pkg <> self ->
        Some (module_url relroot version side pkg entry r.kind head rest)
    | _ -> None
  in
  match r.shape, r.library with
  | Code, _ -> None
  | _, Some lib ->
      let pkg, key = split_library lib in
      let side = if key = "" then side else key in
      Option.bind (find_hosted hosted pkg) (fun entry ->
        module_link pkg entry side)
  | _, None -> (
    match page_link hosted relroot version r.path, components r.path with
    | (Some _ as url), _ -> url
    | None, head :: _ ->
        Option.bind (hosted_head hosted head) (fun (pkg, entry) ->
          module_link pkg entry side)
    | None, [] -> None)

(* Is this unresolved reference a defect of OUR documentation, as opposed to one
   into a dependency we do not host, which is expected and unfixable here?
   Ours are:
   - on a MANUAL page, a page or section of this project that leads nowhere: a
     lowercase head ([server-services.scope]) or a path ([./intro], [//intro]);
     and a page of a package it names ([/eliom/intro]): if the package is missing
     from the table, the table is what is wrong;
   - on an API page, a reference may come from a signature of another package,
     included here. A path is then relative to that package, and a lowercase
     head names a value or type odoc could not reach, typically one the standard
     library's functors document ([key], [elt] in an applied [Map.Make]): not ours
     to fix. So only a reference that names this project ([/demo/intro]) or one
     of its manual pages ([page-"ppx"], [//guide/page-intro]) is ours. Every
     package has an [index]: that name alone tells nothing;
   - a module reference into a project the tables cover, EXCEPT this project's
     own: a reference to a module it does not publish is deliberately left as
     text, not a defect to report on every build. One that names its library
     ([/ppxlib/Ppxlib]) is told from a page by its uppercase letter: at worst, a
     dead page with such a name counts as expected. *)
let is_ours ~hosted ~siblings ~self ~in_api ~pages raw =
  let covered pkg head =
    match pkg with
    | Some (pkg, _) -> pkg <> self
    | None -> List.mem_assoc head siblings
  in
  let is_page name =
    name <> "index"
    && List.exists
         (fun p -> p = name || String.ends_with ~suffix:("/" ^ name) p)
         pages
  in
  let _, path = split_kind raw in
  match split_root path with
  | Some (lib, path) when is_upper path.[0] -> (
      let pkg, _ = split_library lib in
      let hosted = Option.map (fun e -> pkg, e) (find_hosted hosted pkg) in
      match components path with
      | head :: _ -> covered hosted head
      | [] -> false)
  | Some (pkg, _) -> (not in_api) || pkg = self
  | None when path <> "" && (path.[0] = '/' || path.[0] = '.') ->
      let segs = String.split_on_char '/' path in
      let segs = List.filter (fun d -> not (List.mem d [""; "."; ".."])) segs in
      let page, _ = split_section (String.concat "/" segs) in
      (not in_api) || is_page page
  | None -> (
    match components path with
    | [] -> false
    | head :: _ when is_lower head.[0] -> (not in_api) || is_page head
    | head :: _ -> covered (hosted_head hosted head) head)

let deps ~hosted ~relroot ~version ~side ~self s =
  link_unresolved
    (dep_url hosted relroot version side self)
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
            if Filename.check_suffix file ".md"
            then
              foreign_link ~hosted ~versions ~version ~relroot:(base ^ "/../..")
                pkg dirs file anchor
            else
              (* odoc links to pages as [.md]: this is a file of the site,
                 outside the package's directory *)
              target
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
