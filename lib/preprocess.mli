(** Pre-processing of odoc source files.

    wodoc sources use a clean custom raw-markup target, [{%wodoc:DIRECTIVE%}],
    for presentational extensions (containers, classes, images). Stock odoc
    drops unknown raw-markup targets, so the very same source renders as plain
    semantic documentation (e.g. on ocaml.org).

    To render the rich website we instead need odoc to emit the directives so
    that {!Render} can turn them into real HTML. This module rewrites
    [{%wodoc:DIRECTIVE%}] into [{%html:<!--wodoc:DIRECTIVE-->%}], which stock
    odoc preserves (as an HTML comment) in its HTML output.

    The same channel carries what odoc's HTML does not tell of a reference to
    another project, in a [{%html:<!--wodoc:ref KIND /LIBRARY-->%}] marker right
    before it, for {!Resolve} to build its link:
    - its kind. odoc renders a reference it cannot resolve with its path but
      without its kind, so [{!M.type-t}] and [{!M.val-t}] come out alike, and
      the anchor ([#type-t] or [#val-t]) would be a guess;
    - the library it names ([{!/eliom.client/Eliom.Client}]), which odoc_driver
      drops from the address of a reference it resolves;
    - without a label, that it is a reference at all: an unresolved [{!M.t}]
      renders exactly like the inline code [M.t].

    This only applies to source text odoc reads directly (i.e. [.mld] files).
    Markers embedded in [.mli] doc-comments are compiled into [.cmti] before
    odoc sees them and cannot be pre-processed this way. *)

val string : string -> string
(** [string s] rewrites every [{%wodoc:d%}] occurrence in [s] into
    [{%html:<!--wodoc:d-->%}], and puts a [{%html:<!--wodoc:ref KIND /LIBRARY-->%}]
    marker before every reference without a label ([{!r}]), and before one with
    a label ([{{!r}text}]) that has a kind or names a library. [KIND] is [val],
    [type] or [exception], for a last component tagged [val-] (or [value-]),
    [type-] or [exception-], or a target with the old-style prefix [val:],
    [type:]...; it is left out otherwise, as [/LIBRARY] is when the target is not
    of the form [/LIBRARY/Module]. An uppercase letter tells a module from a page:
    a page named so has to be tagged ([{!/eliom/page-README}]). A [{!modules:...}]
    list gets no marker.
    References in code, verbatim, math, raw markup, inline code, the alternative
    text of a media element and the text of [@author], [@since], [@version] and
    [@canonical] are left alone, as is the rest of [s]. [string] is idempotent: a marker
    already in place is not doubled. *)

val tree : string -> unit
(** [tree dir] applies {!string} in place to every [.mld] file below the
    directory [dir], at any depth. Symbolic links are followed, each directory
    once; an entry that cannot be read (a dangling link) is skipped with a
    warning on [stderr]. *)
