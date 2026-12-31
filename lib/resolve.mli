(** Link cross-package "sibling" references odoc left unresolved.

    odoc only resolves references along dependency edges, so a reference to a
    sibling package built in the same tree (but not a dependency) is rendered as
    an [xref-unresolved] span or a bare [<code>] and left dead. This rewrites
    those into relative links within the version's output. The OCaml port of the
    per-project [resolve-siblings.py] scripts; one implementation, the sibling
    table given as data. *)

val html_escape : string -> string
(** HTML-escape the five characters amp, lt, gt, quote and apostrophe (like
    Python's [html.escape]). *)

val is_ref_mark : string -> bool
(** [is_ref_mark s] is whether [s] is what {!Preprocess} says of a reference in
    its marker: a kind, a library ([/eliom.client]), both or nothing. *)

val strip_ref_marks : string -> string
(** [strip_ref_marks page] removes the [<!--wodoc-ref:…-->] sentinels that
    {!Render} leaves before references (see {!Preprocess}). {!html} and
    {!deps} consume the sentinel of a reference they link, and keep the others
    for the next pass and for {!unresolved}: strip what is left at the end. *)

val unresolved : string -> string list
(** [unresolved page] is the references left dead in [page], as odoc prints them,
    in page order: the [xref-unresolved] spans, and the bare [<code>] that follow a
    sentinel. Those in a [<pre>] block or in the synopses of a list of modules,
    which odoc resolves on the module's own page only, are left out. *)

val html :
   siblings:(string * string list) list
  -> base:string
  -> string
  -> string
(** [html ~siblings ~base page] rewrites every sibling reference in [page]
    (both [xref-unresolved] spans and bare [<code>] qualified names), outside
    [<pre>] blocks and the labels of links, and returns the new HTML.
    [siblings] maps a top module to the path segments of its own directory under
    the version root (e.g. ["Ppx_lwt"] -> [["lwt_ppx"; "Lwt_ppx"; "Ppx_lwt"]]);
    [base] is the relative path from the page to that root. A
    [<!--wodoc-ref:KIND-->]
    sentinel right before a reference gives its kind, which odoc does not
    render for an unresolved one. Without a sentinel, a last component that
    does not start with an uppercase letter is taken for a type in an
    unresolved path in code (a dotted path in a span with no [title], as odoc
    renders it there), and for a value elsewhere. *)

(** How a hosted project's libraries are laid out under [<dir>/latest/]. Below
    a library, the module path is odoc's in every layout. *)
type layout =
  | Multilib  (** one library per variant under [<dir>.<key>/] *)
  | Root  (** single package at the version root *)
  | Subdir
  (** multi-package project, each opam package under its own [<pkg>/] *)

val layout_of_string : string -> layout
(** Parse a [hosted] layout token: ["multilib"]/["true"] -> [Multilib],
    ["subdir"] -> [Subdir], anything else (["root"]/["false"]) -> [Root]. *)

val is_ours :
   hosted:(string * (string * layout * string)) list
  -> siblings:(string * string list) list
  -> self:string
  -> in_api:bool
  -> pages:string list
  -> string
  -> bool
(** [is_ours ~hosted ~siblings ~self ~in_api ~pages raw] is whether the
    unresolved reference [raw] (as odoc titles its span) is a defect of {e this}
    documentation rather than one into a dependency the site does not host,
    whose spans are expected and cannot be repaired locally ([Stdlib],
    [Ppxlib]). Ours are:

    - on a manual page ([in_api] is false), a page or section of this project that
      leads nowhere: a lowercase head ([intro.scope]) or a path in the current
      package ([./intro], [//intro]); and a page of a package it names
      ([/eliom/intro]): if the package is missing from [hosted], the table is what
      is wrong;
    - on an API page, a page of [self] ([/demo/intro]), or a reference that names
      one of [pages], this build's manual pages (their paths, without the
      extension). Any other one comes from an included signature of another
      package: a page of that package, or a value or type odoc could not reach,
      typically what the standard library's functors document ([key], [elt] in an
      applied [Map.Make]), which no change here can fix;
    - a module reference the tables cover, except into [self]: a project's
      reference to a module it does not publish is deliberately left as text.
      The same goes for one that names its library ([/ppxlib/Ppxlib]). *)

val deps :
   hosted:(string * (string * layout * string)) list
  -> relroot:string
  -> version:(string -> string)
  -> side:string
  -> self:string
  -> string
  -> string
(** [deps ~hosted ~relroot ~version ~side ~self page] rewrites cross-PROJECT
    references to a hosted Ocsigen project into relative links: resolved
    ocaml.org dep links, [xref-unresolved] spans, and the references without a
    label, a bare [<code>] that only the [<!--wodoc-ref:…-->] sentinel before it
    tells from inline code. [hosted] maps a package to
    [(dir, layout, wrapper)]; a [Subdir] entry also matches any package
    extending its key with a [-]/[_] separator (whole-family match). [relroot]
    is the path from the page to the shared root holding every project;
    [version dir] is the version directory to link to in the project deployed
    in [dir] (["latest"], ["dev"] so that a development manual documents
    against development APIs, or the release an older manual describes);
    [side] is ["server"]/["client"]/[""] (a sided target with no side falls
    back to its server library), unless the reference names its library, as
    [{!/eliom.client/Eliom.Client}] does; [self] is the package being documented
    (its own leftover refs are kept as text). A reference in the label of a link
    or in a [<pre>] block is only text. The OCaml port of [resolve-deps.py].
    As in {!html}, a [<!--wodoc-ref:KIND-->] sentinel gives the kind of the
    reference it precedes, hence its anchor ([#type-t] rather than
    [#val-t]), and an unresolved path in code links a lowercase last
    component as a type. *)

val ocaml_org_versions : string -> (string * string) list
(** [ocaml_org_versions page]: the [(package, version)] pairs of the ocaml.org
    documentation links in [page] ([https://ocaml.org/p/<pkg>/<version>/doc/…]),
    the first version seen for each package. *)

val markdown :
   hosted:(string * (string * layout * string)) list
  -> versions:(string * string) list
  -> version:(string -> string)
  -> own:string list
  -> deployed:(string -> string)
  -> base:string
  -> src:string
  -> out:string
  -> string
  -> string
(** [markdown ~hosted ~versions ~version ~own ~deployed ~base ~src ~out page]
    rewrites the links of the Markdown twin [page] that cross a package
    boundary. odoc's Markdown backend has no remap: such a link is relative to
    odoc's output tree, where each package is a directory, and leads nowhere
    once deployed. [src] is the page's path in that tree ([<pkg>/…]), [out] its
    deployed path under the version root, and [base] the relative path from it
    to that root.

    A link into one of the [own] packages (those this build documents) is
    re-aimed at where [deployed] (a path in odoc's tree to its deployed path)
    puts the target, when it does not reach it already. A link into another
    package goes, as {!deps} does in the HTML, to the deployed page of a
    [hosted] project, in the directory [version d], [d] being the directory
    the project deploys in (here its Markdown twin),
    else to the package's documentation on ocaml.org, at the version given by
    [versions] (["latest"] when absent). Links in fenced code blocks, absolute
    links and anchors are left alone, and so is a link out of the package to
    anything but a [.md] page: a file published with the site. *)
