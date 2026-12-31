# Commands

The `wodoc` command-line tool exposes one subcommand per pass of the [pipeline](./overview.md). Each subcommand corresponds to a library module of the same name (see the [API overview](./api.md)).

## `wodoc preprocess`

```text
wodoc preprocess <file.mld>
```
Rewrite `{%wodoc:..%}` markers into `{%html:%}` so stock odoc keeps them as HTML comments. Run this on each source before odoc. See [`Wodoc.Preprocess`](./Wodoc-Preprocess.md).

## `wodoc render`

```text
wodoc render [--strip-anchors] <odoc.html>
```
Turn the markers in odoc's HTML into real, nested HTML: containers, classes, images, and the `<p>`\-hoisting that makes block containers possible. See [`Wodoc.Render`](./Wodoc-Render.md).

## `wodoc assemble`

```text
wodoc assemble --template <tmpl.html> [--current <id>] [--no-preamble] [--flat]
               [--keep-anchors] [--base <b>] [--menu <f>] [--subproject <s>]
               [--menu-current <id>] [--leftnav <f>]
               [--blog-config <c>] [--blog-base <b>] [--byline <t>]
               [--mdlink <href>] <odoc.html>
```
Wrap rendered odoc HTML in a site template, filling the `{{title}}`, `{{preamble}}`, `{{toc}}` and `{{content}}` holes (and `{{banner}}`, left empty) and marking the current navigation entry. `assemble` runs `render` internally, so a typical per-page build is just `preprocess` → odoc → `assemble`.

A site usually shares one menu across every page and project: `--menu <f>` fills a `{{menu}}` hole with that fragment, `--subproject <s>` its `{{subproject}}` label, `--menu-current <id>` highlights the current project in it (scoped to the menu), and `--leftnav <f>` fills every `{{leftnav}}` hole (left column and mobile drawer) from one source. `--base <b>` fills `{{base}}` (the relative path to the doc root). `--byline <t>` inserts a `<p class="wodoc-blog-meta">` just after the page title (e.g. a blog post's "date, author"). `--mdlink <href>` adds a `<link rel="alternate" type="text/markdown">` advertising the page's Markdown twin. `--blog-config <c>` expands a `{%wodoc:blog-latest%}` marker on the page with the latest-posts fragment of the blog declared in config `<c>` (so a page built through this low-level path (e.g. a site home) can carry the blog listing, like `wodoc build` does for the turn-key path), `--blog-base <b>` giving the relative path from the page to the blog root. See [`Wodoc.Assemble`](./Wodoc-Assemble.md) and [the `(blog …)` stanza](./config.md).

## `wodoc nav`

```text
wodoc nav --api <indexdoc> --base <b> --lib <l> [--wrapper <W>] [--heading <h>] [--skip-title <t>]..
```
Render an API module navigation `<nav>` fragment from a curated odoc index (`{N title}` section headings \+ `{!modules: …}` lists), writing to stdout. `--lib` / `--wrapper` place the module pages; `--skip-title` drops page-title sections. Used internally by `wodoc build` for the per-variant API nav of a project with `(variants …)` (see [config](./config.md)).

The **manual's own navigation is not built here**: it is declared declaratively in the project's [`doc/wodoc`](./config.md) config, in the `(nav …)` stanza (or taken from the manual's own tree with `(page-tree)`), and rendered by `wodoc build`. (Earlier versions built it from a wikicréole `menu.wiki`; that is gone.) See [`Wodoc.Nav`](./Wodoc-Nav.md).

## `wodoc resolve-refs`

```text
wodoc resolve-refs --base <b> --sibling <Mod=seg/seg/..> [--sibling ..] <file>..
wodoc resolve-refs --relroot <r> --side <s> [--self <pkg>] [--version <v>]
                   --hosted <pkg=dir:multilib:wrapper> [--hosted ..] <file>..
```
Link references odoc left dead, rewriting the given files *in place*. With `--sibling`, cross-PACKAGE references to a sibling built in the same tree (the sibling table maps a top module to its directory path). With `--hosted`, cross-PROJECT references to another hosted Ocsigen project (both resolved ocaml.org dep links and unresolved references), relative to `--relroot`; `--self` keeps the project's own leftover refs as text. `--version` is the target's version directory, `latest` by default. `wodoc build` passes `dev` for a `dev` manual, so a development doc links against development APIs. Given both, the command links the siblings first, as `wodoc build` does. See [`Wodoc.Resolve`](./Wodoc-Resolve.md).

The comments `<!--wodoc-ref:…-->` that `wodoc render` and `wodoc assemble` leave in the page are for these passes. `--hosted` comes last and removes them. A page that does not go through it keeps them; they do not show.

## `wodoc convert`

```text
wodoc convert [--odoc-refs] [--api-side <side>] <file.wiki>
```
A best-effort wikicréole → `.mld` converter to migrate an existing manual: headings, lists, links, code blocks, `{%wodoc:%}` markers for classes and containers, and odoc references from `<<a_api>>`/`<<a_manual>>`. The output is meant to be reviewed by hand. `--odoc-refs` emits native odoc references (`{!M}`) for `a_api` links instead of relative HTML links, for a manual built in the same package as its API. `--api-side <side>` sets the default API side for a sided (client/server) manual. See [`Wodoc.Convert`](./Wodoc-Convert.md).

## `wodoc build`

For the end-to-end picture (home page, prose pages, navigation, theme, multiple projects and deployment) see [Building a complete site](./building-a-site.md).

```text
wodoc build --config <doc/wodoc> --out <dir> [--menu <menu.html|URL>] [--label <v>]
            [--src <odoc _html>] [--latest] [--local] [--mld-dir <d>] [--nav <f>]
            [--strict-refs] [--dep-version <dir>=<version>]..
```
`--menu` is optional: without it, wodoc generates a default top bar. Pass it to use your own shared site menu: a local file *or* an `http(s)` URL (fetched with curl), so a project's CI can point straight at the one canonical copy, with no wrapper script to download it first.

`--strict-refs` fails the build on markup that was meant to become a link or an image and did not: a reference odoc could not resolve and no rewriting pass could repair, or a wikicréole image a wiki conversion left behind (`{{file.png|alt}}`: odoc has no image syntax, so it survives as literal text). Every build reports those; `--strict-refs` is how a doc CI keeps them from shipping.

`--dep-version <dir>=<version>` makes the cross-project links into the `(hosted …)` project deployed in `<dir>` go to its `<version>` docs instead of `latest` (or `dev` for a `dev` build). A manual for an older release passes it for each project, so that it links to the APIs of the release it describes (e.g. the Ocsigen tutorial 8\.0, which documents Eliom 12: `--dep-version eliom=12.1`). Repeat it for several projects.

Only *repairable* references count. A reference into a dependency the site does not host (`Stdlib`, `Ppxlib`) is expected and nothing here can fix it, as is a project's reference to one of its own modules it does not publish, and as is what a signature of another package brings to an API page (a reference to a page of that package, or to a value or type odoc could not reach: `key`, `elt` in an applied `Map.Make`); those are counted apart, on one line. What is reported is a page reference by its path (a missing entry in `(hosted …)`, or a wrong page name), a page or section of this project that leads nowhere, and a module reference into a project the tables cover. On an API page, a page reference is reported only if it names this project or one of its manual pages. The synopses in a list of modules are skipped: odoc resolves their references on the module's own page, not in the copy. In an `.mli` doc comment, a dead reference with no label is not reported: odoc renders it like inline code.

`--local` makes the build viewable offline: the pages reference the site's shared assets by absolute path (`/css/…`, `/img/…`) which 404 on a bare build, so `--local` fetches them from the `--menu` URL's site into the parent of `--out`. Serve that parent with any static server (e.g. `python3 -m http.server`) to see the themed pages locally.

The turn-key command: assemble a whole odoc HTML tree into the themed site from ONE per-project config file (a dune-style S-expression `doc/wodoc`, fully documented in [Configuration](./config.md)), replacing a project's `build.sh` *and* its hand-written navigation (`menu.wiki` / `nav.html` / `leftnav.html` / `template.html`, all gone). It generates the page template and the left navigation (version selector, on-this-page, the config-declared nav), then fills the shared menu, marks the current project/package, resolves sibling references and ships the assets, the version redirect and the `latest` symlink. Without `--src` it builds the odoc HTML itself: `dune build @doc` by default, or (when the config has `(odoc-driver <pkg> …)`) `odoc_driver <pkg> … --remap` on the *installed* packages (the engine ocaml.org uses), needed for a package whose libraries share module names (`(variants …)`) and would collide under `dune build @doc`.

### Markdown twins and the llms.txt index (for AIs)

Alongside the themed HTML, `wodoc build` emits a **Markdown twin** of every page, so the documentation is consumable by AIs/LLMs as plain Markdown (the [llms.txt](https://llmstxt.org/) convention). It uses odoc's Markdown backend (`odoc markdown-generate`, or the `@doc-markdown` dune alias) on the *same* compiled artifacts that produce the HTML, so nothing is recompiled. The `.md` files are placed next to their `.html` pages (odoc's Markdown layout is flat, `Mod/Sub/index.html` has the twin `Mod-Sub.md`), and each HTML page advertises its twin with `<link rel="alternate" type="text/markdown">`.

Two index files are written at the version root: `llms.txt` (the project name, a one-line summary, then a Manual and an API section linking every page) and `llms-full.txt` (all pages concatenated, for single-shot ingestion). odoc's package list is left out, like its HTML page. The name is the `(title …)` label and the summary the first paragraph of the landing page, unless the config's `(llms …)` stanza gives others (see [Configuration](./config.md)). The site's root `/llms.txt` (built by the vitrine) links each project's `llms.txt` in turn.

The twins are **free of wodoc markers**: odoc's Markdown backend passes raw markup through verbatim, so the `{%wodoc:%}` directives would otherwise land in them as HTML comments. Markdown has neither containers nor classes, so the presentational ones are dropped; those that carry content are kept: `img` as a Markdown image, `iframe` as a link to the page it shows, and the target of `a` (a link around a whole block) carried over to the block's first heading, or around a one-line block. `wodoc render --markdown <page.md>` applies that pass on its own, for a site that builds its twins by hand.

The links of the twins **lead to the same pages as the HTML**. odoc's Markdown backend has no `--remap`: a reference into another package is a link relative to odoc's own output tree, where each package is a directory, and leads nowhere once the site is deployed. wodoc re-aims it the way it does the HTML: at the twin of a project the site hosts (the `(hosted …)` table, in its `dev` or `latest` docs like the HTML, or the version `--dep-version` gives), else at the package's documentation on ocaml.org, at the version the HTML links to. A link between two packages of the project follows the pages the manual-root layout moves.

Markdown generation is **on by default**, and a project that asks for it **fails the build** when it cannot produce it: the twins and the indexes are published files, and a version directory is deployed wholesale (the doc CI replaces it), so a build that skipped them quietly would delete the twins already online. Disable them per project with `(markdown false)` in the config (see [Configuration](./config.md)), for example for a project whose Markdown output is not yet useful.

### Releasing a stable version

```text
wodoc release --site <gh-pages-dir> --version <v> [--from dev]
```
`release` **does not build anything**: it *freezes a directory that is already deployed*. The CI only ever (re)builds `<site>/dev`, and a stable version is a copy of that `dev` snapshot taken at release time. Run it on a checkout of the `gh-pages` branch, then commit and push.

| Flag | Meaning |
| --- | --- |
| `--site <gh-pages-dir>` | a working copy of the project's `gh-pages` branch, the deployed site root that holds `dev/`, the version directories, the `latest` symlink and `versions.json` |
| `--version <v>` | the name of the new frozen version directory to create, e.g. `12.0` |
| `--from <dir>` | the *existing* directory to copy from (default `dev`) |
It copies `<site>/<from>` → `<site>/<version>`, points the copy's links into the other projects' `dev` docs at their `latest` docs, repoints the `latest` symlink at `<version>`, (re)writes the project-root redirect to `latest/` and the project-root `404.html` (see the version selector below), and regenerates `versions.json`. Older version directories are left untouched.

```text
# on the gh-pages checkout, after dev has been built & deployed
git clone -b gh-pages git@github.com:ocsigen/eliom eliom-gh
wodoc release --site eliom-gh --version 12.0
cd eliom-gh && git add -A && git commit -m "doc: release 12.0" && git push
```
A release's docs are therefore **exactly the `dev` docs at that point**, with no rebuild. This is the procedure for *odoc-driver* projects (eliom, ocsigen-toolkit, ocsigen-start), whose `build` documents the *installed* package: you cannot cheaply rebuild an old version from source, so you freeze the current `dev` instead.

The one change is to the links into other projects: a `dev` build links against their `dev` docs (a development doc documents against development APIs), and a frozen version must not follow them as they move on. `release` rewrites exactly the links wodoc emitted for them (relative, climbing from the page to the root of the co-located projects, then into `<project>/dev/`) to `<project>/latest/`, in the HTML pages, in their Markdown twins and in `llms-full.txt`. To repair a version frozen before `release` did it:

```text
wodoc pin-deps --site <gh-pages-dir> --version <v>
```

### Documenting an older tag or branch

`release` cannot reach back into git history: it only freezes the current `dev`. To build the docs of an **older tag or a branch**, check it out and run `build` with that `--label` (and `--latest` if it should become the current version):

```text
git checkout v0.1.0
wodoc build --config doc/wodoc --out <gh-pages>/0.1.0 --label 0.1.0 \
            --menu https://ocsigen.org/doc/menu.html --latest
```
`--label <v>` names the output (version) directory: it is the version segment of the deployed URL (`/<project>/<v>/…`) and the entry added to the version selector (default `dev`); `--latest` repoints the `latest` symlink at this build. This is the *rebuild-from-ref* path, used by `dune build @doc` projects (those without `(odoc-driver …)`), where `build` compiles the checked-out sources. In CI it is a manual workflow run: set the workflow's `label` input to the version, `ref` to the tag/branch, and tick `set_latest`. (For an odoc-driver project the same idea means installing that version of the package first, since `build` documents the installed package, not the checkout.)

### The version selector

Each page carries a version `<select>` in its left column. Both `build` and `release` (re)write a `versions.json` manifest at the project root, the single source of truth listing `dev` first, then the version directories newest-first (numeric, so `10.0.0` sorts above `2.0.0`), with the directory the `latest` symlink points at recorded under `"latest"`. The page script reads it and rebuilds the menu on load, so even an old frozen page lists the current set without being rewritten. A release therefore rewrites no page of an older version.

The entry that `latest` points at is labelled *"`<v>` (latest)"* and keeps the canonical `/<project>/latest/` URL when chosen; other versions navigate to their own numbered URL. The menu is built statically too (as a fallback baked into the page), so it still works if the manifest cannot be fetched.

Choosing a version keeps the current page when it exists in that version, and otherwise goes to that version's index: pages move between versions (a renamed module, a merged manual page). A page frozen by an older wodoc swaps the version segment blindly; for it, and for old external links, `release` (and `build --latest`) writes a `404.html` at the project root, which GitHub Pages serves for any missing path of the site. It sends the reader to the index of the requested version, or to `latest` when that version does not exist. It finds the project prefix on its own (the shortest prefix of the path that serves a `versions.json`), so it works at any deploy path.

The two mechanisms are independent. Without the `404.html`, the selector of the pages built by this wodoc still falls back to the version's index; only the pages frozen by an older wodoc and the old external links reach the host's generic 404 page, as before. The next `release` writes the file, so a site gets it without any action; to cover a site already released right away, copy the `404.html` of any release to the root of the `gh-pages` branch. Netlify and Cloudflare Pages serve a root `404.html` the same way; on another host, declare it as the error page of the site, or leave it: it is a harmless file there.

### API variants

A package whose API comes in variants (libraries sharing module names, such as the server and client sides of Eliom, Ocsigen Toolkit and Ocsigen Start) adds a `(variants …)` block: one `(variant <key> …)` per library, each with its `(lib <library>)`, a curated `(indexdoc <file>)` (turned into a section-grouped module nav), a `(heading …)`, the `(wrapper <Module>)` the modules sit under and an optional `(note …)`. wodoc then gives every page its variant's API nav, a body class (`wodoc-<key>`), a variant switch and a notice above the title naming the variant, and shares one manual nav across the variants (from the config's `(section …)` blocks, like any project). The `(hosted …)` block lists the sibling projects whose cross-references odoc points at `ocaml.org`: wodoc rewrites those to relative links into their wodoc docs (other dependencies stay on `ocaml.org`). The whole build is still ONE declarative `doc/wodoc` and a single `wodoc build`, no `build.sh`.

### Manual at the version root

A single-package `dune build @doc` project puts BOTH its manual and its API under a `<package>/` subdirectory, unlike an odoc-driver project (eliom) whose manual sits at the version root. Add `(manual-root)` to deploy the package at the version root instead (strip the leading `<package>/` from output paths, the `(landing …)` and the `(nav …)` links), so `ocsigen.org/<project>/<v>/page.html` is the manual URL and cross-project links resolve. Internal links are relative, so the uniform strip keeps them valid.

### Manual-only / archived projects (no `dune build @doc`)

A project with no buildable library API (an archived project such as ocsimore, or a tool whose libraries are internal such as html\_of\_wiki) has nothing for `dune build @doc` to render. Point `(mld-dir <dir> [<package>])` at a directory of `.mld` pages and wodoc builds them straight with odoc (preprocess → compile → link → html-generate, no dune); the optional second atom is the parent id of the pages (the project by default), and the files under `<dir>/files` are assets of the pages (`{image!files/x.png}`). The pages *are* the manual: the landing `index.html` is a real page (no redirect). The left nav is the config's `(nav …)` sections like any project (in-page anchors are just links with a `#fragment`); a project that builds *several* version directories with different manuals passes each version's nav with `--nav <file>` (same `(nav …)` syntax) instead. Add `(flat)` if the first content straddles odoc's preamble boundary. `(static-copy <src> <dest>)…` copies trees in verbatim, e.g. a frozen API snapshot that can no longer be recompiled, or a manual image.

The syntax-highlight starter is always shipped as `wodoc-highlight.js` and loaded version-relatively. Its built-in default is *Ocsigen-oriented*: on top of plain OCaml it teaches odoc's bundled `highlight.js` the eliom (`let%client` / `%server` / `%shared` / `%rpc`, `~%x` injection), lwt (`let*` / `and*` / `let+`) and js\_of\_ocaml (`##`) syntax, so any Ocsigen project colours correctly with no per-project file. A project whose code blocks use yet another syntax overrides the shipped file with `(highlight …)` in the config. See [`Wodoc.Build`](./Wodoc-Build.md).

## `wodoc blog-nav`, `wodoc blog-feed` and `wodoc blog-llms`

```text
wodoc blog-nav  --config <doc/wodoc> [--base <b>]
wodoc blog-feed --config <doc/wodoc> --base-url <origin> [--blog-path <p>]
                [--feed-path /feed.xml] [--title <t>] [--author <a>]
wodoc blog-llms --config <doc/wodoc> --md-dir <odoc md dir> --out <blog root>
                [--title <t>] [--summary <s>]
```
Helpers for a blog (the `(blog …)` stanza, see [config](./config.md)) built through the low-level path rather than `wodoc build`. `blog-nav` prints the blog's left-nav block (one entry per post, newest first) to feed `assemble --leftnav`; `--base` is the page's relative path to the blog root.

`blog-feed` prints an **Atom feed** of the posts, for syndication (e.g. OCaml Planet). A post's URL is `base-url ^ blog-path ^ "/" ^ <post path>` (so `--base-url https://ocsigen.org --blog-path /blog` yields `https://ocsigen.org/blog/…`); the feed advertises itself at `base-url ^ feed-path` (default `/feed.xml`). Entry bodies are the post excerpt; the feed `updated` is the newest post's date (stable across rebuilds).

`blog-llms` publishes the blog for AIs and LLMs. It reads odoc's Markdown rendering of each post from `--md-dir` (`<slug>.md`, as `odoc markdown-generate` writes it) and writes, under the blog root `--out`: the post's Markdown twin next to its HTML page (`posts/<slug>.md` for `(out posts)`), with the wodoc markers dropped and a `"Published on <date> by <author>."` line under the title; then `llms.txt`, which lists the posts newest first with their date, author and excerpt, and `llms-full.txt`, every twin in one file. `--title` (default `Blog`) and `--summary` fill the index header. A post with no rendering fails the command before anything is written.

All three read post metadata via [`Wodoc.Blog`](./Wodoc-Blog.md).

## `wodoc sitemap`

```text
wodoc sitemap --base <URL> --listing <url-path>=<file>.. [--min-size <bytes>]
```
Prints a [sitemap](https://www.sitemaps.org/protocol.html) of a site made of several repositories, such as ocsigen.org, where each project publishes its docs from its own `gh-pages` branch. It reads listings of files rather than the files, so that the repositories need not be downloaded.

Each `--listing` gives the URL path a listing is served at (`eliom/latest`, or nothing for the site root) and a file, which can be a pipe such as `/dev/stdin`. The file has one line per file, `<size><TAB><path>`, the path relative to that URL path. The listing of a local branch comes from `git ls-tree -r --format='%(objectsize)%x09%(path)' <tree>`: a path that git puts in double quotes (for its unusual bytes) is unquoted, and a submodule, which git lists with `-` as its size, is skipped. The listing of a remote branch comes, without cloning it, from the GitHub trees API, which truncates a tree too large for one answer (the `error` below stops on it). The API gives the paths as they are, so a path that really starts with a double quote is read as git quoting, and most likely rejected:

```sh
gh api 'repos/ocsigen/eliom/git/trees/gh-pages:13.0?recursive=1' \
  --jq 'if .truncated then error("truncated tree") else
         .tree[] | select(.type == "blob") | "\(.size)\t\(.path)" end'
```
The sitemap lists every HTML file other than a `404.html`, with an `index.html` given as its directory, under `--base`: the `http://` or `https://` URL of the site root, such as `https://ocsigen.org`, with no query or fragment. The HTML files under `--min-size` bytes, 1024 by default, are left out: they are the redirection stubs of renamed pages, and a wodoc page is always larger.

A listing with no page gets a warning, as it is most likely one that failed to be written. The command fails if a listing has a malformed line, or if the sitemap would list no page, more than the 50,000 a sitemap may list, or a URL longer than the 2048 bytes a sitemap allows.

## Putting it together

The turn-key way is a single `wodoc build` per version, configured by `doc/wodoc`. Under the hood that chains `preprocess | odoc | assemble` per page (with `nav`/`resolve-refs` for the left navigation and cross-package links), using `convert` once up front to bring a legacy wiki manual over to `.mld`. This very site is built that way; see [`doc/wodoc`](https://github.com/ocsigen/wodoc/blob/master/doc/wodoc) (the config) in the repository, and the shared site menu served at [`/doc/menu.html`](https://ocsigen.org/doc/menu.html) (one canonical copy reused by every Ocsigen project), for a complete, working example.
