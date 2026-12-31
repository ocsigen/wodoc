# Changes

## 1.0

Simplified setup: `wodoc build` now produces a styled, self-contained site with
no theme configuration:

- A built-in default theme is shipped as `wodoc.css` and a default top bar is
  generated, both linked by per-version relative paths (the site works at any
  deploy path). `--menu` is now optional (it overrides the default bar), and the
  stylesheet is chosen by `(css …)`: a relative href is copied into the build, an
  absolute/URL href is used verbatim; omitting it ships the built-in theme.
- The highlight starter is always linked relatively (no shared absolute path).

Config simplifications (breaking):

- `(client-server …)` is renamed `(variants …)`, with one `(variant <key> …)`
  per library instead of `(server …)`, `(client …)`: the same mechanism serves
  any package whose libraries share module names. The switch is now
  `.wodoc-variant-switch`, with a `.wodoc-variant-<key>` button per variant,
  instead of `.cs-switch` and `.cs-<key>`; the body class `wodoc-<key>` is
  unchanged. A key is a lowercase identifier, and a variant needs its
  `(lib …)`. `(variants …)` implies `(odoc-driver <project>)`, so declare only
  the variants block, not both.
- `(mld-dir <dir> [<package>])` can carry the odoc package inline; `mld-package`
  still sets it when the directory is passed on the CLI (`--mld-dir`).
- The `pub` stanza is renamed `url-prefix`.
- A stanza wodoc does not read is an error, with the file name and the stanzas
  expected there, where it used to be ignored: at the top level of the config,
  inside `(variants …)` and `(blog …)`, and among the sections and entries
  of a `(nav …)`, in the config or a `--nav` file. A `(pub …)` left in place of
  `(url-prefix …)` kept building with the default prefix, and a mistyped nav
  entry vanished from the menu, with no warning. The retired stanzas name their
  replacement. Any config error is now reported with its file name instead of
  as an uncaught exception.
- Likewise, `wodoc build` rejects an option it does not take, an option given
  twice (except `--dep-version`), an option without its value and an argument
  that belongs to no option, where it used to ignore them or keep the last one.
- A block container a marker opens or closes (`section`, `header`, `nav`, …) is
  taken out of the paragraph odoc wraps the marker in, at either end of it. A
  closing tag left inside ended that paragraph where the browser saw it, leaving
  an empty `<p></p>` inside the container, right after a heading, where it shows.
- Direct-mld builds link every page against all the others, so references between
  the pages of a manual resolve. They used to be compiled and linked one page at
  a time, which left every reference to a not-yet-compiled page dead.
- Direct-mld builds compile the files under `<mld-dir>/files` as odoc assets of
  the pages, so `{image!files/x.png}` resolves, as it does for the pages of a
  package on ocaml.org. The pages are compiled the way odoc_driver does it, with
  the package (or else the project) as parent id. For a project with no
  package, this also fixes the links of the Markdown twins to its own pages,
  which pointed to ocaml.org.
- The Markdown twins no longer carry the wodoc markers. odoc's Markdown backend
  passes raw markup through verbatim, so every directive reached the twin as an
  HTML comment: the site's own `index.md` held 100 of them and the tutorial's
  `basics.md` 134, which defeats the point of a readable twin. The
  presentational directives are dropped; `img` becomes a Markdown image,
  `iframe` a link to the page it shows, and the target of `a` is carried over to
  its block's first heading (or around a one-line block), so no image or link is
  lost. `wodoc render --markdown`
  applies the pass for a site that builds its twins by hand.
- The Markdown twins and the `llms.txt`/`llms-full.txt` indexes are now required:
  a build that cannot produce them fails, where it used to warn and carry on.
  They are published files and a version directory is deployed wholesale, so a
  skipped generation deleted the twins already online while the CI stayed green.
  `(markdown false)` opts a project out, as before.
- The links of the Markdown twins into other packages work. odoc's Markdown
  backend has no remap, so they were relative to odoc's build tree and led
  nowhere once deployed: hundreds of them in Eliom's twins (TyXML, Lwt, the
  standard library…). They now lead to the twin of the page in a hosted
  project, else to the package's documentation on ocaml.org. `release` and
  `pin-deps` also pin the twins' links to the latest docs.
- `wodoc blog-llms` gives a flat-site blog what `wodoc build` gives a project's
  documentation: a Markdown twin of each post, with its publication date and
  authors under the title, and the blog's `llms.txt` and `llms-full.txt`.
  A post's author is now every `@author` tag, not only the first one.
- `wodoc sitemap` writes the sitemap of a site made of several repositories,
  such as ocsigen.org, from listings of their files with their sizes (as
  `git ls-tree` or the GitHub trees API give them), so that no page needs to be
  downloaded. The HTML files under `--min-size` bytes (1024 by default) are taken
  to be redirection stubs and left out.
- A blog excerpt is no longer cut inside a UTF-8 character, which made the Atom
  feed invalid when the 240th byte fell in an accented letter.
- odoc's package list is left out of the Markdown twins, as it is of the HTML.
  It showed up as a manual page in `llms.txt`, and in a manual-root project it
  replaced the landing's twin, so the index summed the project up with a list
  of packages.
- An `(llms (title …) (summary …))` stanza sets how `llms.txt` presents the
  project, for a project whose site label is short or whose landing page does
  not open with a description. Without a landing paragraph, the summary is
  now a neutral line instead of one naming Ocsigen.
- `(odoc-driver <pkg> …)` takes its packages as a list, as well as one quoted
  string. The list form was read as no setting at all, with no warning, so the
  project silently built with `dune build @doc` instead (js_of_ocaml did).
- A single-package odoc-driver project can land on its `index.mld`
  (`(landing index.html)`). The root `index.html` of its tree was taken for
  odoc's package list and skipped, and the version root redirect that replaced
  it pointed at itself: a redirect loop on the home page.

Directives:

- `{%wodoc:iframe src=… title=…%}` shows another page inside a page, such as a
  live demo published with the documentation. Stock odoc drops it.

Navigation:

- `(page-tree [<index>])` in a `(nav …)` section is the manual tree odoc 3
  builds from the manual's directories (`odoc-pages/<dir>/`, ordered by
  `@children_order`), read from the `sidebar.json` odoc_driver writes. The
  left column then follows the same tree as ocaml.org, from one source,
  instead of a hand-written list that can drift from the manual. The tree
  starts with its index page; a directory is a sub-heading, linked to its
  index page unless it is `@toc_status hidden`.
- Without a `(nav …)` stanza, the left column is that manual tree, when
  odoc_driver wrote a `sidebar.json`.
- A page listed more than once in the left column is reported with a warning.
- The manual pages installed in subdirectories of `odoc-pages/` get their
  wodoc markers preprocessed too (odoc-driver builds).

Cross-project references:

- `(hosted …)` is now honoured by every project, not only the ones with
  variants: a project without them (a tutorial, tyxml…) had its cross-project
  references left as plain text. A reference to a `multilib` target from a page
  with no variant of its own now goes to the target's server library.
- Module references odoc could not resolve now reach module types (a component
  named in all caps deploys under `module-type-<NAME>/`) and projects declared
  with no wrapper module, whose own root module names the reference
  (`Js_of_ocaml.Js.t`, `Lwt.bind`).
- Links into a wrapped project keep odoc's nested module path
  (`Eliom/Content/Html/`) instead of flattening it (`Eliom_content/Html/`).
  The flat path only matched docs built before the project was wrapped, and
  led to a missing page on current ones. A reference to the wrapper alone
  (`Eliom`) now links to its page instead of staying as text.
- A reference odoc could not resolve keeps the kind the `.mld` source gave it
  (`{!M.type-t}`, `{!M.exception-E}`, `{!type:M.t}`): it links to `#type-t` or
  `#exception-E`, where wodoc used to guess `#val-t` for every lowercase name.
- A type odoc could not resolve in a signature (`'a Lwt.t` in a `val`) links to
  `#type-t`, not `#val-t`, in another project as in a sibling package.
- A reference without a label (`{!Ot.Spinner}`) to a module or a page of another
  project becomes a link in an `.mld` page. odoc renders it like inline code when
  it cannot resolve it, so it used to stay as text.
- A link to another project keeps the class and the attributes that
  `{%wodoc:@ …%}` gives to the reference, as a link made by odoc does.
- `wodoc resolve-refs` accepts `--sibling` and `--hosted` together.
- `{!/eliom.client/Eliom.Client}`, odoc's syntax to name a library, links to that
  library of a `multilib` project. Without it, the link goes to the server library
  from a manual page. In a `subdir` project, it reaches the modules not named
  after their package (`{!/lwt.unix/Lwt_unix}`).
- A reference whose label holds markup, such as `{{!Ot.Spinner}[Ot.Spinner]}`,
  becomes a link: only plain text labels did. A label with a `&` or a `<` is no
  longer escaped twice, a link to an operator (`{!Lwt.(>>=)}`) has the right
  anchor, and a sibling's name that is already the label of a link does not get a
  second link inside the first.
- A resolved link to a manual page in a subdirectory of another project's manual
  (`workflow/mobile.html` in Eliom) goes to that page, not under a library
  (`eliom.server/workflow/mobile.html`, a missing page).
- A `dev` manual links into the other projects' `dev` docs (a released one still
  into their `latest`), so a development doc documents against development APIs.
  `wodoc release`, which freezes `dev` without rebuilding it, points those links
  of the frozen copy at the `latest` docs; the versions released before kept
  following the dependencies' `dev` docs. `wodoc pin-deps --site <s> --version
  <v>` repairs such a version.
- `wodoc build --dep-version <dir>=<version>` makes the links into a hosted
  project go to the docs of that version instead of `latest` (or `dev`), so
  that a manual for an older release links to the APIs of that release.
- `wodoc requalify-xrefs` is removed. It rewrote the flat module links of a doc
  built against a release from before a wrapper (`Eliom_content`) into the
  wrapped paths the current releases deploy (`Eliom/Content`). A manual for such
  a release now links to that release's docs, with `--dep-version`.
- Every build now reports the markup that was meant to become a link or an image
  and did not (a dead reference, a wikicréole image the wiki conversion left
  behind) and `wodoc build --strict-refs` makes that a build failure, for a doc
  CI to catch it at the source. References into a dependency the site does not
  host (`Stdlib`, `Ppxlib`), a project's references to its own unpublished
  modules, and those that a signature of another package brings to an API page (to
  a page of that package, or to a name odoc could not reach: `key`, `elt` in an
  applied `Map.Make`) are counted apart: expected, and not repairable there. The
  synopses in a list of modules are skipped: odoc resolves their references on the
  module's own page, not in those copies. A dead reference without a label is
  reported too, except in an `.mli` doc comment, where nothing tells it from inline
  code.

API variants:

- Each API page starts with a notice naming its variant
  (`.wodoc-variant-notice`), with a link to the same page in each other variant
  that shares its wrapper module, or to that variant's index when the page has
  no counterpart there. A variant's `(note …)` adds a sentence to it, such as
  where its code runs.
- The variant switch is made of plain links, computed at build time like the
  notice: `.wodoc-variant-switch a.wodoc-variant-<key>`, where 0.1 had
  `.cs-switch button.cs-<key>`. The 0.1 buttons rewrote the URL in the browser
  and led to a 404 for a module that exists in one variant only. The link of
  the page's own variant has the `current` class.

Version selector:

- Choosing a version whose tree lacks the current page (a renamed module, a
  merged manual page) goes to that version's index, instead of a 404.
- `wodoc release` (and `wodoc build --latest`) writes a `404.html` at the project
  root, which GitHub Pages serves for any missing path: it sends the reader to the
  index of the requested version, or to `latest`. It covers the pages frozen by an
  older wodoc, whose selector cannot tell a missing page, and old external links.
- A `latest` that is not a symlink (a stale copy of a version directory, left by
  an older doc setup) is replaced by one, with a note. The link used to be
  created inside it, and `/latest/` kept serving the stale copy.

Rebuilds:

- `(static-copy <src> [<dest>])` replaces its destination, so a second build in
  the same output no longer copies the tree inside the previous copy
  (`api/api-snapshot/…`), and a file removed from the source disappears from the
  copy. The destination must be a relative path inside the version directory,
  with no `.` or `..` segment; a malformed entry is an error instead of being
  dropped, and so is a failed copy.
- Each build starts from empty work trees (`_wodoc-html`, `_wodoc-md`). A page
  renamed or removed since the previous build used to stay there, in odoc's
  sidebar and in the published site.

## 0.1

First release: an odoc driver that builds complete, styled websites from `.mld`
and `.mli` sources. It provides:

- `Preprocess`: rewrite `{%wodoc:..%}` markers into `{%html:<!--wodoc:..-->%}`
  so stock odoc preserves them as HTML comments.
- `Render`: turn the markers in odoc's HTML output into real, correctly nested
  HTML: containers (`div`/`a`/`span`, the semantic blocks
  `section`/`header`/`nav`/`article`/`aside`/`footer`, and `end`), multi-level
  attribute injection
  (`@ S0 | S1 | S2`, html_of_wiki's `@@` equivalent: successive nesting levels, e.g.
  table / row / cell, mirroring html_of_wiki's `@@a@b@c@@`; each section may
  start with a 1-based sibling index to reach the Nth row/cell rather than the
  first, sibling skipping respecting nesting), and self-contained
  images (`img`). Hoists structural tags out of odoc's forced `<p>` wrappers.
  A standalone `@` marker targets the following element (paragraph, table,
  heading…); empty `<p>` left behind by a marker are dropped. Optional
  `strip_anchors` removes odoc's empty hover-link anchors from headings (useful
  for website pages and required when a heading sits inside a clickable link).
  Attribute values may be quoted (`class="a b c"`) to hold several classes;
  balanced inline elements (e.g. `<a>text</a>`) are left untouched, only tags
  that span paragraphs are hoisted.
- `Convert` / `wodoc convert`: best-effort wikicréole → `.mld` converter (a
  migration aid): headings, bold/italic/monospace, links, lists, code blocks,
  `<<div/span/header>>` wrappers, `<<|...>>` comments, `@@class@@` attributes,
  images and `\\` line breaks. `{{{...}}}` becomes verbatim, `<<code lang|...>>`
  becomes a highlighted code block (a `class=` on it, e.g. Eliom's
  server/client/shared, is kept as a wodoc attribute marker for side colouring),
  and indented headings/lists are recognised.
  `<<a_api [text=..]|module M / val M.f>>` becomes an odoc reference
  (`{!M}` / `{{!M}text}`); with a `subproject`/`project` (or the `--api-side`
  default for a sided manual) it becomes a relative link into the themed API
  (`../<pkg>.<side>/<path>/index.html`, or another project's `/wodoc/<P>/…`),
  with the right page and odoc anchor for a `val`/`type` (`#val-x`/`#type-x`).
  `<<a_manual chapter=c [fragment=f]|text>>` becomes a relative link to the
  sibling manual page (`c.html[#f]`), robust for hyphenated chapters, section
  anchors and same-side, and valid on both ocaml.org and ocsigen.org; with
  `project=` it links to that project's manual. Headings are
  normalised so each page emits a single level-0 title (`{0}`): a second
  top-level heading is demoted, and a page without one promotes its first
  heading. A leading `@@id="x"@@` anchor on a heading becomes an odoc heading
  label (`{N:x ...}`) so cross-page fragment references resolve. Output is meant
  to be reviewed by hand.
- `Assemble`: build a full page: extract the odoc parts, render the content
  fragment (never the template chrome), fill a project-provided template
  (holes `{{title}}`/`{{preamble}}`/`{{toc}}`/`{{content}}`), mark the current
  navigation entry via `data-wodoc-page`. `?preamble` toggles the page title;
  `?flat` concatenates the inner preamble and content for full-width pages whose
  containers span the odoc preamble/content boundary. The chrome stays in the
  project, wodoc stays generic.
- `Nav`: render a project's API module navigation from a curated odoc index
  (`{N title}` sections + `{!modules: …}` lists), used by `wodoc build` for a
  client/server project's per-side module list. A manual's own navigation is
  declared in the `doc/wodoc` config (the `(nav …)` stanza), not from a
  wikicréole menu.
- `Resolve`: link references odoc left dead: cross-package "sibling" references
  built in the same tree, and cross-project references to other hosted projects,
  rewriting the HTML in place. A hosted project declares its deployed layout
  (`multilib` / `root` / `subdir`); a `subdir` entry rewrites links to a
  multi-package project (e.g. `js_of_ocaml`, `tyxml`) into its per-package
  `<pkg>/` subtree and matches the whole opam family (`js_of_ocaml-lwt`, …).
- `Config` / `Build` / `wodoc build`: the turn-key command. From one declarative
  `doc/wodoc` config it runs `dune build @doc` and assembles a project's whole
  site (shared menu, generated left navigation and version selector, sibling
  reference resolution, assets and version redirect), replacing a hand-written
  build script and its navigation HTML. The left navigation is declared in the
  config's `(nav (section …) (api-section …) (link …))` stanza (there is no
  `menu.wiki`): manual `(section …)` blocks are shared even by client/server
  projects. `(group <heading> …)` nests sub-headings for a multi-level menu;
  `(link)` paths that are absolute (`/…`) or URLs are emitted verbatim. A
  project whose versions have different manuals passes a per-version nav with
  `wodoc build --nav <file>` (same `(nav …)` syntax). In direct-mld mode, a
  `files/` directory next to the pages (`<mld-dir>/files`) is copied verbatim to
  the site root, so pages referencing `files/…` (images, examples) resolve. The
  version selector shows `dev` first
  then the versions newest-first (numeric), labels the `latest` target
  `"<v> (latest)"`, and is rebuilt on load from a `versions.json` manifest at the
  project root (regenerated by every build/release) so frozen pages stay current.
  The page stylesheets are set by `(css <href> …)`: relative hrefs are copied into
  each build and linked per-version, giving a self-contained site that works at
  any deploy path; it defaults to the Ocsigen-hosted `/css/style.css` and
  `/css/ocsigen-odoc.css`.
- `Blog` / `(blog …)`: an ultra-simple blog. A post is a plain `.mld` named
  `YYYY-MM-DD-slug.mld` (the date prefix is the publication date, so posts sort
  newest-first with no metadata file); the author is odoc's `@author`, the title
  the page heading, the excerpt the first body paragraph. `wodoc build` builds
  each post like any page, auto-lists them in a generated left-nav section, and
  expands a landing marker (`{%html:<!--wodoc-blog-latest-->%}`, or
  `{%wodoc:blog-latest%}` in preprocessed builds) into a styled "latest posts"
  list (`.wodoc-blog-list`/`-card`/`-title`/`-meta`/`-excerpt`). Generic: no
  project-specific assumptions; styled from the project's own stylesheet. A page
  built through the low-level `wodoc assemble` path (e.g. a separately built site
  home) can carry the same listing with `--blog-config`/`--blog-base`. For such a
  build, `wodoc blog-nav` prints the left-nav block and `wodoc blog-feed` prints
  an Atom feed of the posts (syndication, e.g. OCaml Planet).
- Markdown twin & `llms.txt`: alongside the HTML, `wodoc build` emits a Markdown
  twin of every page (odoc's markdown backend) and an `llms.txt`/`llms-full.txt`
  index per project, so the docs stay readable by plain-text tools and LLMs. Each
  HTML page advertises its twin with `<link rel="alternate" type="text/markdown">`
  (low-level: `wodoc assemble --mdlink`). On by default; `(markdown false)` in the
  config turns it off.
- `wodoc requalify-xrefs`: post-pass over a co-located multi-project site that
  fixes flat cross-project links to a wrapped library (`Eliom_content` →
  `Eliom/Content`): a doc built against a release from before the library was
  wrapped names the reference by the flat path, while the current release
  deploys it under its wrapper; the non-uniform mapping (renamed vs kept module
  names) is resolved by probing the target tree.
- `wodoc release`: the stable-version release procedure: freeze the CI-built
  `dev/` as `<version>/`, repoint the `latest` symlink and refresh the
  `versions.json` manifest (the only file a release rewrites; the CI only
  rebuilds `dev/`, and releases are frozen snapshots of it).
- Tests: cram suites for the converter, the renderer, the release procedure and
  the blog (end-to-end `wodoc build`).
- Documentation: a README describing the approach, the pipeline and the
  authoring rules.
- Distributed under the MIT license.
