(* Wodoc.Resolve.deps links a hosted project in the version directory that
   [version] gives for its deploy directory, both for a reference odoc resolved
   (an absolute ocaml.org link) and for one it left unresolved. *)

let hosted =
  Wodoc.Resolve.
    [ "eliom", ("eliom", Multilib, "Eliom")
    ; "ocsigenserver", ("ocsigenserver", Root, "Ocsigen")
    ; "tyxml", ("tyxml", Subdir, "Tyxml") ]

let version = function "eliom" -> "12.1" | _ -> "latest"

let deps =
  Wodoc.Resolve.deps ~hosted ~relroot:"../.." ~version ~side:"" ~self:"tuto"

let failures = ref 0

let check name ~expected actual =
  if actual <> expected
  then (
    incr failures;
    Printf.printf "%s:\n  expected %S\n  got      %S\n" name expected actual)

let () =
  check "resolved module of a pinned project"
    ~expected:
      {|<a href="../../eliom/12.1/eliom.server/Eliom_content/Html/index.html">x</a>|}
    (deps
       {|<a href="https://ocaml.org/p/eliom/12.1.0/doc/Eliom_content/Html/index.html">x</a>|});
  check "resolved manual page of a pinned project"
    ~expected:{|<a href="../../eliom/12.1/server-services.html#void">x</a>|}
    (deps
       {|<a href="https://ocaml.org/p/eliom/12.1.0/doc/server-services.html#void">x</a>|});
  check "resolved module of an unpinned project"
    ~expected:
      {|<a href="../../ocsigenserver/latest/Ocsigen_server/index.html">x</a>|}
    (deps
       {|<a href="https://ocaml.org/p/ocsigenserver/7.0/doc/Ocsigen_server/index.html">x</a>|});
  check "unresolved page reference of a pinned project"
    ~expected:{|<a href="../../eliom/12.1/server-params.html">params</a>|}
    (deps
       {|<span class="xref-unresolved" title="/eliom/server-params">params</span>|});
  if !failures > 0 then exit 1
