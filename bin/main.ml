open Wodoc.Util

(* The Markdown twins and the llms.txt index are published files, not a bonus: a
   project deploys its version directory with clean:true, so a build that quietly
   skipped them would DELETE the twins already online and still report success. A
   project that asks for them (the default) therefore fails when it cannot produce
   them; one with no use for them opts out with [(markdown false)] in its config. *)
let markdown_failed what =
  Printf.eprintf
    "wodoc build: %s\nwodoc build: the Markdown twins and llms.txt are part of the site; fix the\n\  error above, or opt out with (markdown false) in the wodoc config.\n"
    what;
  exit 1

(* wodoc's work trees ([_wodoc-html], [_wodoc-md]) are rebuilt from scratch on
   every build: a page renamed or removed since the previous build would
   otherwise stay in them, in odoc's sidebar and in the published site. *)
let reset_work_dirs dirs =
  List.iter
    (fun d ->
       if Sys.command ("rm -rf " ^ Filename.quote d) <> 0
       then (
         prerr_endline ("wodoc build: cannot remove " ^ d);
         exit 1))
    dirs

(* Render every linked [.odocl] under [odocls] with odoc's markdown backend into
   [out], producing a flat-module markdown tree parallel to the HTML one (used by
   the odoc_driver route, which keeps its linked odocls). Source-implementation
   odocls ([impl-*]) are skipped: they need markdown-generate-source and are not
   doc pages. Returns [out]; a page that fails to render is a page missing from
   the site, so the build stops there (see {!markdown_failed}). *)
let generate_markdown ~odocls ~out =
  let oks = ref 0 and fails = ref 0 in
  let rec walk dir =
    Array.iter
      (fun e ->
         let p = Filename.concat dir e in
         if try Sys.is_directory p with _ -> false
         then walk p
         else if
           Filename.check_suffix p ".odocl"
           && not (String.starts_with ~prefix:"impl-" (Filename.basename p))
         then
           if
             Sys.command
               (Printf.sprintf "odoc markdown-generate %s -o %s 2>/dev/null"
                  (Filename.quote p) (Filename.quote out))
             = 0
           then incr oks
           else incr fails)
      (try Sys.readdir dir with _ -> [||])
  in
  (try Sys.mkdir out 0o755 with _ -> ());
  walk odocls;
  if !oks = 0
  then markdown_failed "odoc markdown-generate produced no page"
  else if !fails > 0
  then
    markdown_failed
      (Printf.sprintf "odoc markdown-generate failed on %d of %d pages" !fails
         (!oks + !fails))
  else out

let usage () =
  prerr_endline
    "wodoc - an odoc driver for complete styled websites\n\nUsage:\n\  wodoc preprocess <file.mld>\n\      rewrite {%wodoc:..%} -> {%html:<!--wodoc:..-->%}\n\  wodoc render [--markdown] <odoc.html|odoc.md>\n\      turn wodoc markers in odoc HTML into real HTML (--markdown: drop them\n\      from odoc's Markdown output, keeping images and block-link targets)\n\  wodoc assemble --template <tmpl.html> [--current <id>] [--menu <f>]\n\                 [--subproject <s>] [--menu-current <id>] [--leftnav <f>]\n\                 [--blog-config <c>] [--blog-base <b>] [--byline <t>] [--mdlink <href>] <odoc.html>\n\      wrap rendered odoc HTML in a site template (--blog-config expands a\n\      {%wodoc:blog-latest%} marker with that blog's latest-posts fragment;\n\      --byline inserts a meta line after the title)\n\  wodoc nav --api <indexdoc> --base <b> --lib <l> [--wrapper <W>] [--heading <h>]\n\            [--skip-title <t>]..\n\      build an API module navigation fragment from a curated odoc index\n\  wodoc resolve-refs --base <b> --sibling <Mod=seg/seg/..> [--sibling ..] <file>..\n\      link cross-package sibling references (rewrites files in place)\n\  wodoc convert <file.wiki>\n\      best-effort wikicréole -> .mld migration aid (review the output)\n\  wodoc build --config <doc/wodoc> --out <dir> --menu <menu.html|URL> [--label <v>]\n\              [--src <odoc _html>] [--latest] [--local] [--mld-dir <d>] [--nav <f>]\n\              [--strict-refs] [--dep-version <dir>=<version>]..\n\      turn-key: assemble a whole odoc tree into the themed site from a config\n\      (--menu accepts a local file or an http(s) URL, fetched with curl;\n\       --local also fetches the shared /css//img/ assets for local preview;\n\       --strict-refs fails the build on a dead ref or a leftover wiki image;\n\       --dep-version links a hosted project's <version> docs, not latest or dev)\n\  wodoc release --site <gh-pages-dir> --version <v> [--from dev]\n\      freeze <site>/<from> as the stable <site>/<version> + repoint `latest`\n\  wodoc pin-deps --site <gh-pages-dir> --version <v>\n\      point the links of <site>/<v> into other projects' dev docs at their\n\      latest (release does it; this repairs a version frozen before)\n\  wodoc blog-nav --config <doc/wodoc> [--base <b>]\n\      the blog's left-nav block (for assemble --leftnav)\n\  wodoc blog-feed --config <doc/wodoc> --base-url <origin> [--blog-path <p>]\n\                  [--feed-path /feed.xml] [--title <t>] [--author <a>]\n\      an Atom feed of the blog posts (syndication, e.g. OCaml Planet)\n\  wodoc blog-llms --config <doc/wodoc> --md-dir <odoc md dir> --out <blog root>\n\                  [--title <t>] [--summary <s>]\n\      the posts' Markdown twins, plus the blog's llms.txt and llms-full.txt\n\  wodoc requalify-xrefs --site <root> [--wrapped <dir>=<Wrapper>]..\n\      fix flat cross-project links to wrapped libs (Eliom_content -> Eliom/Content)\n\      by probing the co-located target trees under <root>\n\  wodoc sitemap --base <URL> --listing <url-path>=<file>.. [--min-size <bytes>]\n\      a sitemap.xml of the pages of file listings (<size><TAB><path> per line),\n\      skipping the HTML files under --min-size bytes (1024: redirection stubs)\n\nExcept resolve-refs, build, release, pin-deps, blog-llms and requalify-xrefs\n(which write files), each command writes to stdout.";
  exit 2

(* minimal flag parser: returns (assoc of --flag value, positional args) *)
let parse_args args =
  let rec go flags pos = function
    | f :: v :: rest when String.length f > 2 && String.sub f 0 2 = "--" ->
        go ((String.sub f 2 (String.length f - 2), v) :: flags) pos rest
    | a :: rest -> go flags (a :: pos) rest
    | [] -> flags, List.rev pos
  in
  go [] [] args

(* [checked_args cmd ~known ~repeatable args]: [parse_args args], failing on
   an option [cmd] does not take, on an option outside [repeatable] given
   twice, on an option given last without its value and on any other leftover
   argument, so that a typo cannot be silently ignored. [--help] and [-h]
   print the usage. *)
let checked_args cmd ~known ~repeatable args =
  if List.mem "--help" args || List.mem "-h" args then usage ();
  let flags, pos = parse_args args in
  let fail fmt =
    Printf.ksprintf
      (fun m ->
         Printf.eprintf "wodoc %s: %s\n" cmd m;
         exit 2)
      fmt
  in
  ignore
    (List.fold_left
       (fun seen (k, v) ->
          if not (List.mem k known)
          then fail "unknown option --%s" k
          else if
            String.starts_with ~prefix:"--" v
            && List.mem (String.sub v 2 (String.length v - 2)) known
          then fail "option --%s needs a value" k
          else if List.mem k seen && not (List.mem k repeatable)
          then fail "option --%s given twice" k
          else k :: seen)
       [] flags);
  (match pos with
  | [] -> ()
  | a :: _ when String.starts_with ~prefix:"--" a ->
      let k = String.sub a 2 (String.length a - 2) in
      if List.mem k known
      then fail "option %s needs a value" a
      else fail "unknown option %s" a
  | a :: _ -> fail "unexpected argument %s" a);
  flags

(* Resolve a blog's [(dir …)] relative to the config file (like dune paths),
   so it is found regardless of the build script's cwd (e.g. the vitrine builds
   the site home from doc/vitrine but reads the blog declared in doc/blog). *)
let resolve_blog cfg (c : Wodoc.Config.t) =
  match c.blog with
  | Some b when Filename.is_relative b.dir ->
      { c with
        blog = Some {b with dir = Filename.concat (Filename.dirname cfg) b.dir}
      }
  | _ -> c

(* read a config (or a --nav file) with [parse]; a malformed or unknown stanza
   is a user error, reported with the file name instead of an uncaught
   exception *)
let read_config parse f =
  match parse (read_file f) with
  | v -> v
  | exception Wodoc.Sexp.Error m ->
      Printf.eprintf "wodoc: %s: %s\n" f m;
      exit 1

let config_of cfg = resolve_blog cfg (read_config Wodoc.Config.of_string cfg)

(* The opam packages of an [(odoc-driver …)] build, a space-separated list. The
   first one is the main one: its subtree holds the manual, and a project with
   no [(packages …)] is assembled from that subtree alone. *)
let driver_packages pkg =
  List.filter (fun s -> s <> "") (String.split_on_char ' ' pkg)

(* the package whose subtree is the whole site, for such a project *)
let single_package (c : Wodoc.Config.t) =
  match c.odoc_driver with
  | Some pkg when c.packages = [] -> (
    match driver_packages pkg with p :: _ -> Some p | [] -> None)
  | _ -> None

let () =
  match Array.to_list Sys.argv with
  | _ :: "convert" :: args -> (
      let odoc_refs = List.mem "--odoc-refs" args in
      let args = List.filter (fun a -> a <> "--odoc-refs") args in
      let flags, pos = parse_args args in
      match pos with
      | file :: _ ->
          let default_side =
            Option.value ~default:"" (List.assoc_opt "api-side" flags)
          in
          print_string
            (Wodoc.Convert.wiki_to_mld ~default_side ~odoc_refs (read_file file))
      | [] -> usage ())
  | _ :: "preprocess" :: file :: _ ->
      print_string (Wodoc.Preprocess.string (read_file file))
  | _ :: "render" :: args -> (
      let strip_anchors = List.mem "--strip-anchors" args in
      (* the same markers reach odoc's Markdown output, where they have to be
         dropped rather than turned into tags (see {!Wodoc.Render.markdown}) *)
      let md = List.mem "--markdown" args in
      match
        List.filter
          (fun a -> not (String.length a > 2 && String.sub a 0 2 = "--"))
          args
      with
      | file :: _ ->
          let s = read_file file in
          print_string
            (if md
             then Wodoc.Render.markdown s
             else Wodoc.Render.html ~strip_anchors s)
      | [] -> usage ())
  | _ :: "assemble" :: args -> (
      let preamble = not (List.mem "--no-preamble" args) in
      let flat = List.mem "--flat" args in
      let keep_anchors = List.mem "--keep-anchors" args in
      let bools = ["--no-preamble"; "--flat"; "--keep-anchors"] in
      let args = List.filter (fun a -> not (List.mem a bools)) args in
      let flags, pos = parse_args args in
      match List.assoc_opt "template" flags, pos with
      | Some tmpl, file :: _ ->
          let current =
            Option.value ~default:"" (List.assoc_opt "current" flags)
          in
          let base = Option.value ~default:"" (List.assoc_opt "base" flags) in
          let menu =
            match List.assoc_opt "menu" flags with
            | Some f -> read_file f
            | None -> ""
          in
          let subproject =
            Option.value ~default:"" (List.assoc_opt "subproject" flags)
          in
          let menu_current =
            Option.value ~default:"" (List.assoc_opt "menu-current" flags)
          in
          let leftnav =
            match List.assoc_opt "leftnav" flags with
            | Some f -> read_file f
            | None -> ""
          in
          (* --mdlink <href>: advertise this page's Markdown twin with a
             <link rel="alternate" type="text/markdown"> (fills {{mdlink}}), so
             pages built via the low-level assemble path (e.g. the site vitrine)
             expose their .md version like the turn-key build does. *)
          let mdlink =
            match List.assoc_opt "mdlink" flags with
            | Some href ->
                Printf.sprintf
                  "  <link rel=\"alternate\" type=\"text/markdown\" href=\"%s\"/>\n"
                  href
            | None -> ""
          in
          let template = read_file tmpl in
          let page =
            Wodoc.Assemble.page ~preamble ~flat
              ~strip_anchors:(not keep_anchors) ~base ~menu ~subproject
              ~menu_current ~leftnav ~mdlink ~template ~current (read_file file)
          in
          (* --blog-config <doc/blog wodoc>: expand a {%wodoc:blog-latest%} marker
             on this page with the latest-posts fragment of that blog (so a page
             built via the low-level assemble path — e.g. a site home — can carry
             the listing, like `wodoc build` does for the turn-key path).
             --blog-base is the relative path from this page to the blog root. *)
          let page =
            match List.assoc_opt "blog-config" flags with
            | None -> page
            | Some cf -> (
              match (config_of cf).blog with
              | None -> page
              | Some b ->
                  let bbase =
                    Option.value ~default:"" (List.assoc_opt "blog-base" flags)
                  in
                  Wodoc.Blog.expand
                    ~fragment:
                      (Wodoc.Blog.latest_fragment ~base:bbase b
                         (Wodoc.Blog.posts b))
                    page)
          in
          (* --byline <text>: insert a styled byline (e.g. "date — author") right
             after the page title, matching the blog listing's meta line. *)
          let page =
            match List.assoc_opt "byline" flags with
            | None -> page
            | Some text ->
                Str.replace_first
                  (Str.regexp_string "</h1>")
                  (Printf.sprintf "</h1>\n<p class=\"wodoc-blog-meta\">%s</p>"
                     text)
                  page
          in
          print_string page
      | _ -> usage ())
  | _ :: "nav" :: args -> (
      let flags, _ = parse_args args in
      match List.assoc_opt "base" flags, List.assoc_opt "api" flags with
      | Some base, Some idx_f ->
          let lib = Option.value ~default:"" (List.assoc_opt "lib" flags) in
          let wrapper =
            Option.value ~default:"" (List.assoc_opt "wrapper" flags)
          in
          let heading =
            Option.value ~default:"Modules" (List.assoc_opt "heading" flags)
          in
          let skip =
            List.filter_map
              (fun (k, v) -> if k = "skip-title" then Some v else None)
              flags
          in
          print_string
            (Wodoc.Nav.api ~wrapper ~heading ~skip ~base ~lib (read_file idx_f))
      | _ -> usage ())
  | _ :: "resolve-refs" :: args ->
      (* rewrites the given files IN PLACE (like the resolve-*.py scripts).
         --hosted selects cross-PROJECT mode (resolve-deps.py); otherwise
         --sibling selects cross-PACKAGE mode (resolve-siblings.py). *)
      let flags, files = parse_args args in
      let base = Option.value ~default:"" (List.assoc_opt "base" flags) in
      let hosted =
        List.filter_map
          (fun (k, v) ->
             if k <> "hosted"
             then None
             else
               match String.split_on_char '=' v with
               | [pkg; spec] -> (
                 match String.split_on_char ':' spec with
                 | [dir; layout; wrapper] ->
                     Some
                       ( pkg
                       , (dir, Wodoc.Resolve.layout_of_string layout, wrapper)
                       )
                 | _ -> None)
               | _ -> None)
          flags
      in
      let transform =
        if hosted <> []
        then
          let relroot =
            Option.value ~default:base (List.assoc_opt "relroot" flags)
          in
          let version =
            Option.value ~default:"latest" (List.assoc_opt "version" flags)
          in
          let side = Option.value ~default:"" (List.assoc_opt "side" flags) in
          let self = Option.value ~default:"" (List.assoc_opt "self" flags) in
          Wodoc.Resolve.deps ~hosted ~relroot
            ~version:(fun _ -> version)
            ~side ~self
        else
          let siblings =
            List.filter_map
              (fun (k, v) ->
                 if k <> "sibling"
                 then None
                 else
                   match String.index_opt v '=' with
                   | None -> None
                   | Some i ->
                       let m = String.sub v 0 i in
                       let segs =
                         List.filter
                           (fun s -> s <> "")
                           (String.split_on_char '/'
                              (String.sub v (i + 1) (String.length v - i - 1)))
                       in
                       Some (m, segs))
              flags
          in
          Wodoc.Resolve.html ~siblings ~base
      in
      List.iter
        (fun f ->
           let src = read_file f in
           let out = transform src in
           if out <> src
           then (
             let oc = open_out_bin f in
             output_string oc out; close_out oc))
        files
  | _ :: "build" :: args -> (
      let set_latest = List.mem "--latest" args in
      let local = List.mem "--local" args in
      let strict_refs = List.mem "--strict-refs" args in
      let args =
        List.filter
          (fun a -> a <> "--latest" && a <> "--local" && a <> "--strict-refs")
          args
      in
      let flags =
        checked_args "build"
          ~known:
            [ "config"
            ; "out"
            ; "menu"
            ; "label"
            ; "src"
            ; "md-src"
            ; "mld-dir"
            ; "nav"
            ; "dep-version" ]
          ~repeatable:["dep-version"] args
      in
      let req k =
        match List.assoc_opt k flags with Some v -> v | None -> usage ()
      in
      let cfg = req "config" in
      let c = config_of cfg in
      (* per-version overrides: a manual-only project with one config but several
         version directories (e.g. tuto's tutos/<v>/manual, distinct per version)
         passes --mld-dir, and --nav for that version's left navigation (a file in
         the same [(nav …)] syntax as the config stanza), instead of hardcoding. *)
      let c =
        match List.assoc_opt "mld-dir" flags with
        | Some d -> {c with mld_dir = Some d}
        | None -> c
      in
      let c =
        match List.assoc_opt "nav" flags with
        | Some f -> {c with nav = read_config Wodoc.Config.nav_of_string f}
        | None -> c
      in
      (* --dep-version <dir>=<version>, repeatable: the version a manual for an
         older release links to in a hosted project, instead of its latest. *)
      let dep_pins =
        List.fold_left
          (fun pins (k, v) ->
             if k <> "dep-version"
             then pins
             else
               let fail why =
                 Printf.eprintf "wodoc build: --dep-version %s: %s\n" v why;
                 exit 1
               in
               match String.index_opt v '=' with
               | None | Some 0 -> fail "expected <dir>=<version>"
               | Some i ->
                   let dir = String.sub v 0 i
                   and ver = String.sub v (i + 1) (String.length v - i - 1) in
                   if not (List.exists (fun (_, (d, _, _)) -> d = dir) c.hosted)
                   then
                     fail
                       (dir ^ " is not the directory of a (hosted ..) project")
                   else if not (Wodoc.Util.is_version_segment ver)
                   then fail (Printf.sprintf "bad version %S" ver)
                   else if List.mem_assoc dir pins
                   then fail (dir ^ " is pinned twice")
                   else (dir, ver) :: pins)
          [] (List.rev flags)
      in
      let label = Option.value ~default:"dev" (List.assoc_opt "label" flags) in
      (* --src points at a prebuilt odoc _html tree; without it, build it here.
         The build method comes from the config: odoc_driver on the installed
         package for a project with variants (they share module names,
         so `dune build @doc` collides), else plain `dune build @doc`. *)
      (* [src] is the odoc _html tree to assemble; [md_src] (when [Some]) is the
         parallel odoc markdown tree, copied verbatim next to the HTML by Build.run
         so AIs/LLMs get a clean .md twin of every page (see [Build.run ~md_src]).
         [md_package] names the package when [md_src] is the subtree of a single
         package in odoc's tree, rather than the tree itself. *)
      let src, md_src, md_package =
        match List.assoc_opt "src" flags with
        | Some s ->
            ( s
            , (if c.markdown
               then List.assoc_opt "md-src" flags
               else
                 None
                 (* trees made beforehand have the shape the config's own route
                 gives them *))
            , single_package c )
        | None -> (
          match c.mld_dir with
          | Some dir ->
              (* Direct-mld build (manual-only / archived project, no dune @doc):
                   compile every .mld with odoc straight (preprocess -> compile ->
                   link -> html-generate -> markdown-generate), the way
                   odoc_driver does for the pages of an installed package. The
                   pages get the package as parent id ([mld-package], else the
                   project), so the files under [<mld-dir>/files] can be
                   compiled as assets of the same tree: [{image!files/x.png}]
                   then resolves as it does on ocaml.org. *)
              let work = "_wodoc-html" in
              reset_work_dirs [work];
              let pp = Filename.concat work "pp" in
              let odoc = Filename.concat work "odoc" in
              let html = Filename.concat work "html" in
              let md = Filename.concat work "md" in
              List.iter
                (fun d ->
                   ignore
                     (Sys.command
                        (Printf.sprintf "mkdir -p %s" (Filename.quote d))))
                [pp; odoc; html; md];
              let pkg =
                if c.mld_package = "" then c.project else c.mld_package
              in
              let mlds =
                Sys.readdir dir |> Array.to_list
                |> List.filter (fun e -> Filename.check_suffix e ".mld")
                |> List.sort compare
              in
              if mlds = []
              then (
                prerr_endline ("wodoc build: no .mld in " ^ dir);
                exit 1);
              (* Everything is compiled before anything is linked: [odoc link]
                 only resolves a reference to a page or asset whose .odoc is
                 already in the -P directory, so compiling and linking a page at
                 a time leaves every reference to a not-yet-compiled page dead
                 (alphabetically forward ones, which is most of them in a fresh
                 build). *)
              let run e cmd =
                if Sys.command cmd <> 0
                then (
                  prerr_endline ("wodoc build: odoc failed on " ^ e);
                  exit 1)
              in
              (* odoc names a page after its file: the preprocessed copies keep
                 the names of the sources, in a directory of their own *)
              let odoc_of e =
                Filename.concat (Filename.concat odoc pkg)
                  ("page-" ^ Filename.remove_extension e ^ ".odoc")
              in
              let odocl_of e = odoc_of e ^ "l" in
              List.iter
                (fun e ->
                   let src = Filename.concat pp e in
                   write_file src
                     (Wodoc.Preprocess.string
                        (read_file (Filename.concat dir e)));
                   run e
                     (Printf.sprintf
                        "odoc compile %s --output-dir %s --parent-id %s"
                        (Filename.quote src) (Filename.quote odoc)
                        (Filename.quote pkg)))
                mlds;
              (* The assets: every file under [<mld-dir>/files], with the
                 directory as parent id. Compiling them is enough for the image
                 references to resolve; the files themselves reach the site with
                 the verbatim copy of [files] (see [Build.run]). The [=] form
                 of the options keeps a name starting with a dash a value. *)
              List.iter
                (fun rel ->
                   let rel = Filename.concat "files" rel in
                   run rel
                     (Printf.sprintf
                        "odoc compile-asset --name=%s --output-dir=%s --parent-id=%s"
                        (Filename.quote (Filename.basename rel))
                        (Filename.quote odoc)
                        (Filename.quote (pkg ^ "/" ^ Filename.dirname rel))))
                (Wodoc.Util.files (Filename.concat dir "files"));
              List.iter
                (fun e ->
                   run e
                     (Printf.sprintf
                        "odoc link %s -o %s -P %s --current-package %s"
                        (Filename.quote (odoc_of e))
                        (Filename.quote (odocl_of e))
                        (Filename.quote (pkg ^ ":" ^ Filename.concat odoc pkg))
                        (Filename.quote pkg)))
                mlds;
              List.iter
                (fun e ->
                   (* the markdown twin step is appended unless the project opts
                      out of markdown with (markdown false) *)
                   let md_step =
                     if c.markdown
                     then
                       Printf.sprintf " && odoc markdown-generate %s -o %s"
                         (Filename.quote (odocl_of e))
                         (Filename.quote md)
                     else ""
                   in
                   run e
                     (Printf.sprintf "odoc html-generate %s -o %s%s"
                        (Filename.quote (odocl_of e))
                        (Filename.quote html) md_step))
                mlds;
              let md_src = if c.markdown then Some md else None in
              ( Filename.concat html pkg
              , Option.map (fun m -> Filename.concat m pkg) md_src
              , Some pkg )
          | None -> (
            match c.odoc_driver with
            | Some pkg ->
                (* [pkg] is a space-separated list of opam packages to document
                   (e.g. "js_of_ocaml js_of_ocaml-lwt …" for a multi-package
                   project; one name for a single-package one). odoc_driver
                   documents them all (+ their deps) and --remaps the rest to
                   ocaml.org. The FIRST package is the main one: its subtree
                   holds the manual and is what the site is assembled around. *)
                let pkgs = driver_packages pkg in
                let main_pkg = match pkgs with p :: _ -> p | [] -> pkg in
                (* The installed manual .mld carry {%wodoc:%} markers; rewrite
                   them in place to HTML comments (idempotent), in every
                   directory of the manual tree, so odoc keeps them for
                   Assemble's render pass. Best-effort: skip a package that has
                   no installed odoc-pages. *)
                (let tmp = Filename.temp_file "wodoc-doc" "" in
                 let doc_root =
                   if
                     Sys.command
                       (Printf.sprintf "opam var doc > %s 2>/dev/null"
                          (Filename.quote tmp))
                     = 0
                   then String.trim (read_file tmp)
                   else ""
                 in
                 (try Sys.remove tmp with _ -> ());
                 if doc_root <> ""
                 then
                   List.iter
                     (fun p ->
                        let pages =
                          Filename.concat
                            (Filename.concat doc_root p)
                            "odoc-pages"
                        in
                        if Sys.file_exists pages
                        then Wodoc.Preprocess.tree pages)
                     pkgs);
                (* Interactive examples (toplevel, demos) are a dune alias, not
                   something odoc_driver produces. When the project ships them
                   (doc_manual), build @doc-manual so its assets land in
                   _build/default/manual/files for Build.run's manual_files copy. *)
                (if c.doc_manual
                 then
                   let profile =
                     match c.profile with
                     | Some p -> " --profile " ^ p
                     | None -> ""
                   in
                   if Sys.command ("dune build @doc-manual" ^ profile) <> 0
                   then (
                     prerr_endline "wodoc build: dune build @doc-manual failed";
                     exit 1));
                let work = "_wodoc-html" in
                reset_work_dirs [work; "_wodoc-md"];
                let odocls = Filename.concat work "_odocls" in
                if
                  Sys.command
                    (* [pkg] is the space-separated package list, passed as
                       several args (not quoted as one). --odocl-dir keeps the
                       linked odocls so the markdown backend can render the same
                       resolved artifacts that produced the HTML. *)
                    (Printf.sprintf
                       "odoc_driver %s --remap --html-dir %s --odocl-dir %s" pkg
                       (Filename.quote work) (Filename.quote odocls))
                  <> 0
                then (
                  prerr_endline "wodoc build: odoc_driver failed";
                  exit 1);
                (* markdown twin: render the kept odocls into a parallel tree;
                   layout mirrors the HTML one (per-<pkg> subtrees). Skipped only
                   when the project opts out with (markdown false). *)
                let md_src =
                  if not c.markdown
                  then None
                  else
                    let md = generate_markdown ~odocls ~out:"_wodoc-md" in
                    Some
                      (if c.packages <> []
                       then md
                       else Filename.concat md main_pkg)
                in
                (* Multi-package: each package lands in its own _wodoc-html/<pkg>
                   subtree, so assemble from the root and let (packages …) pick
                   the subtrees. Single-package (no (packages …)): everything is
                   under _wodoc-html/<pkg>, so point straight at it. *)
                ( (if c.packages <> []
                   then work
                   else Filename.concat work main_pkg)
                , md_src
                , single_package c )
            | None ->
                let profile =
                  match c.profile with
                  | Some p -> " --profile " ^ p
                  | None -> ""
                in
                let manual = if c.doc_manual then " @doc-manual" else "" in
                if Sys.command ("dune build @doc" ^ manual ^ profile) <> 0
                then (
                  prerr_endline "wodoc build: dune build @doc failed";
                  exit 1);
                (* markdown twin: the @doc-markdown alias mirrors @doc into
                   _doc/_markdown (flat module layout). Skipped only when the
                   project opts out with (markdown false). *)
                let md_src =
                  if not c.markdown
                  then None
                  else if Sys.command ("dune build @doc-markdown" ^ profile) = 0
                  then Some "_build/default/_doc/_markdown"
                  else markdown_failed "dune build @doc-markdown failed"
                in
                "_build/default/_doc/_html", md_src, None))
      in
      (* --menu is optional: without it, Build uses the built-in default header *)
      let menu = Option.value ~default:"" (List.assoc_opt "menu" flags) in
      try
        Wodoc.Build.run c ~src ~md_src ~md_package ~out:(req "out") ~label ~menu
          ~assets_dir:(Filename.dirname cfg) ~local ~set_latest ~strict_refs
          ~dep_pins
      with
      | Wodoc.Lint.Dead_markup m | Wodoc.Page_tree.Missing m ->
          prerr_endline m; exit 1
      | Wodoc.Build.Missing_markdown m -> markdown_failed m)
  | _ :: "requalify-xrefs" :: args ->
      (* Post-pass over a co-located multi-project site: rewrite flat
         cross-project links to a wrapped library (Eliom_content, from a doc
         built against an unwrapped release) into the qualified path the target
         deploys (Eliom/Content), probing the tree. *)
      let flags, _ = parse_args args in
      let site =
        match List.assoc_opt "site" flags with Some s -> s | None -> usage ()
      in
      let wrapped =
        List.filter_map
          (fun (k, v) ->
             if k = "wrapped"
             then
               match String.index_opt v '=' with
               | Some i ->
                   Some
                     ( String.sub v 0 i
                     , String.sub v (i + 1) (String.length v - i - 1) )
               | None -> None
             else None)
          flags
      in
      let rec walk f dir =
        Array.iter
          (fun e ->
             let p = Filename.concat dir e in
             if try Sys.is_directory p with _ -> false
             then walk f p
             else if Filename.check_suffix p ".html"
             then f p)
          (try Sys.readdir dir with _ -> [||])
      in
      let count = ref 0 in
      walk
        (fun p ->
           let dir = Filename.dirname p in
           let exists href =
             let href =
               match String.index_opt href '#' with
               | Some i -> String.sub href 0 i
               | None -> href
             in
             if href = ""
             then false
             else
               let tgt =
                 if href.[0] = '/'
                 then
                   Filename.concat site
                     (String.sub href 1 (String.length href - 1))
                 else Filename.concat dir href
               in
               Sys.file_exists tgt
               || Sys.file_exists (tgt ^ ".html")
               || Sys.file_exists (Filename.concat tgt "index.html")
           in
           let s = read_file p in
           let out = Wodoc.Resolve.requalify ~wrapped ~exists s in
           if out <> s
           then (
             let oc = open_out_bin p in
             output_string oc out; close_out oc; incr count))
        site;
      Printf.eprintf "wodoc requalify-xrefs: rewrote %d files\n" !count
  | _ :: "release" :: args ->
      let flags, _ = parse_args args in
      let req k =
        match List.assoc_opt k flags with Some v -> v | None -> usage ()
      in
      let from = Option.value ~default:"dev" (List.assoc_opt "from" flags) in
      Wodoc.Build.release ~site:(req "site") ~from ~version:(req "version")
  | _ :: "pin-deps" :: args ->
      let flags, _ = parse_args args in
      let req k =
        match List.assoc_opt k flags with Some v -> v | None -> usage ()
      in
      Wodoc.Build.pin_version_deps ~site:(req "site") ~version:(req "version")
  | _ :: "blog-nav" :: args -> (
      (* the blog's left-nav block, for the low-level assemble path (--leftnav) *)
      let flags, _ = parse_args args in
      match List.assoc_opt "config" flags with
      | None -> usage ()
      | Some cfg -> (
        match (config_of cfg).blog with
        | None -> ()
        | Some b ->
            let base = Option.value ~default:"" (List.assoc_opt "base" flags) in
            print_string (Wodoc.Blog.nav_html ~base b (Wodoc.Blog.posts b))))
  | _ :: "blog-feed" :: args -> (
      (* an Atom feed of the blog posts (syndication, e.g. OCaml Planet) *)
      let flags, _ = parse_args args in
      let req k =
        match List.assoc_opt k flags with Some v -> v | None -> usage ()
      in
      let cfg = req "config" in
      match (config_of cfg).blog with
      | None -> ()
      | Some b ->
          let base_url = req "base-url" in
          let blog_path =
            Option.value ~default:"" (List.assoc_opt "blog-path" flags)
          in
          let feed_path =
            Option.value ~default:"/feed.xml" (List.assoc_opt "feed-path" flags)
          in
          let title =
            Option.value ~default:"Blog" (List.assoc_opt "title" flags)
          in
          let author =
            Option.value ~default:"" (List.assoc_opt "author" flags)
          in
          print_string
            (Wodoc.Blog.feed ~base_url ~blog_path ~feed_path ~title ~author
               (Wodoc.Blog.posts b)))
  | _ :: "blog-llms" :: args -> (
      (* the posts' Markdown twins and the blog's llms.txt / llms-full.txt *)
      let flags, _ = parse_args args in
      let req k =
        match List.assoc_opt k flags with Some v -> v | None -> usage ()
      in
      let cfg = req "config" in
      match (config_of cfg).blog with
      | None ->
          prerr_endline ("wodoc blog-llms: " ^ cfg ^ " declares no (blog …)");
          exit 1
      | Some b -> (
          let title =
            Option.value ~default:"Blog" (List.assoc_opt "title" flags)
          in
          let summary =
            Option.value
              ~default:"Every post of this blog, newest first, as Markdown."
              (List.assoc_opt "summary" flags)
          in
          match
            Wodoc.Blog.write_llms ~md_dir:(req "md-dir") ~out:(req "out") ~title
              ~summary (Wodoc.Blog.posts b)
          with
          | Ok () -> ()
          | Error m ->
              prerr_endline ("wodoc blog-llms: " ^ m);
              exit 1))
  | _ :: "sitemap" :: args ->
      (* a sitemap of a site made of several repositories, from listings of
         their files, so that no page needs to be downloaded *)
      let flags =
        checked_args "sitemap"
          ~known:["base"; "listing"; "min-size"]
          ~repeatable:["listing"] args
      in
      let fail fmt =
        Printf.ksprintf
          (fun m ->
             prerr_endline ("wodoc sitemap: " ^ m);
             exit 1)
          fmt
      in
      let base =
        match List.assoc_opt "base" flags with
        | Some b when Wodoc.Util.is_url b -> b
        | Some b -> fail "--base %s: expected an http:// or https:// URL" b
        | None -> usage ()
      in
      let min_size =
        match List.assoc_opt "min-size" flags with
        | None -> 1024
        | Some s -> (
          match int_of_string_opt s with
          | Some n when n >= 0 -> n
          | _ -> fail "--min-size %s: expected a number of bytes" s)
      in
      let listings =
        List.rev
          (List.filter_map
             (fun (k, v) ->
                if k <> "listing"
                then None
                else
                  match String.index_opt v '=' with
                  | None -> fail "--listing %s: expected <url-path>=<file>" v
                  | Some i -> (
                      let prefix = String.sub v 0 i
                      and file =
                        String.sub v (i + 1) (String.length v - i - 1)
                      in
                      match Wodoc.Util.read_file file with
                      | exception Sys_error m -> fail "%s" m
                      | s -> (
                        match Wodoc.Sitemap.parse_listing s with
                        | Ok files -> Some (prefix, files)
                        | Error m -> fail "%s: %s" file m)))
             flags)
      in
      if listings = [] then usage ();
      let pages = Wodoc.Sitemap.pages ~min_size listings in
      let n = List.length pages in
      if n > Wodoc.Sitemap.max_urls
      then
        fail "%d pages, more than the %d a sitemap may list" n
          Wodoc.Sitemap.max_urls;
      print_string (Wodoc.Sitemap.render ~base pages)
  | _ -> usage ()
