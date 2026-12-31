# Module `Wodoc`

```ocaml
module Assemble : sig ... end
```
Assembly layer: wrap odoc's rendered HTML in a project-provided site template.

```ocaml
module Blog : sig ... end
```
```ocaml
module Build : sig ... end
```
```ocaml
module Config : sig ... end
```
```ocaml
module Convert : sig ... end
```
Best-effort converter from extended wikicréole to odoc `.mld` with wodoc markers.

```ocaml
module Lint : sig ... end
```
Diagnostics on the pages a build has just produced: markup that was meant to become a link or an image and did not.

```ocaml
module Llms : sig ... end
```
Generate the LLM-friendly index files for a built project doc, from the Markdown twin tree that [`Wodoc.Build`](./Wodoc-Build.md) produces in the output directory.

```ocaml
module Nav : sig ... end
```
Build a project's API module navigation from a curated odoc index.

```ocaml
module Page_tree : sig ... end
```
The manual's page tree, as odoc shows it in its sidebar.

```ocaml
module Preprocess : sig ... end
```
Pre-processing of odoc source files.

```ocaml
module Render : sig ... end
```
wodoc rendering pass over odoc's HTML output.

```ocaml
module Resolve : sig ... end
```
Link cross-package "sibling" references odoc left unresolved.

```ocaml
module Sexp : sig ... end
```
```ocaml
module Sitemap : sig ... end
```
A sitemap (sitemaps.org protocol) of the pages of a published site, built from listings of its files with their sizes, so that no page needs to be read: the site can be made of several repositories, listed without being downloaded.

```ocaml
module Theme : sig ... end
```
Built-in default assets shipped by `wodoc build`, so it produces a styled, self-contained site with no theme setup. Each is overridable: the stylesheet via the `(css …)` config stanza, the top menu via `--menu`.

```ocaml
module Util : sig ... end
```
Small helpers shared by wodoc's modules.
