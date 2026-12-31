A build reports the markup that was meant to become a link or an image and did
not: a dead reference, or a wikicréole image the wiki conversion left behind
(odoc has no image syntax, so `{{file.png|alt}}` survives as literal text).
`--strict-refs` turns those reports into a build failure, which is what a doc CI
wants.

References into a dependency the site does not host (`Stdlib`, `Ppxlib`) are
counted apart: they are expected, and no change here can repair them.

  $ mkdir -p doc/manual
  $ cat > doc/manual/intro.mld <<'XEOF'
  > {0 Intro}
  > Read {!page-"details"} next. Not a reference, but a sample of odoc's output:
  > {%html:<pre><span class="xref-unresolved" title="sample">sample</span></pre>%}
  > XEOF
  $ cat > doc/manual/details.mld <<'XEOF'
  > {0 Details}
  > Back to {!page-"intro"}; see also {{!page-"gone"}the missing page}
  > and {{!Stdlib.List}the standard library}.
  > See {!page-"lost"}, {{!page-"gone2"}[code]} and {{!/nopkg/page-x}a package
  > missing from the table}. Inline code is not a reference: [page]. Naming the
  > library changes nothing: {!/ppxlib/Ppxlib.Ast}, {!/demo.client/Demo.Hidden}.
  > {{files/shot.png|a screenshot}}
  > XEOF
  $ cat > doc/wodoc <<'XEOF'
  > (project demo)
  > (title Demo)
  > (url-prefix /demo)
  > (mld-package demo)
  > (flat)
  > XEOF

  $ wodoc build --config doc/wodoc --out site/dev --label dev \
  >   --mld-dir doc/manual --nav /dev/null 2>&1 | grep '^wodoc:'
  wodoc: details.html: leftover wikicréole image: {files/shot.png|a screenshot
  wodoc: 1 leftover wikicréole image in 1 page (--strict-refs makes this fatal)
  wodoc: details.html: unresolved reference: gone, lost, gone2, /nopkg/x
  wodoc: 4 unresolved references in 1 page (--strict-refs makes this fatal)
  wodoc: 3 references into dependencies this site does not host in 1 page

Mutual references resolve: `odoc link` is run over every compiled page, not one
page at a time, which would leave each reference to a not-yet-compiled page dead
(alphabetically forward ones, i.e. most of them in a fresh build).

  $ grep -c 'href="details.html"' site/dev/intro.html
  1
  $ grep -c 'href="intro.html"' site/dev/details.html
  1

The build fails under `--strict-refs`, naming what to fix, and never over a
dependency it cannot reach:

  $ rm -rf _wodoc-html site
  $ wodoc build --config doc/wodoc --out site/dev --label dev \
  >   --mld-dir doc/manual --nav /dev/null --strict-refs 2> log
  [1]
  $ grep '^wodoc:' log
  wodoc: details.html: leftover wikicréole image: {files/shot.png|a screenshot
  wodoc: 1 leftover wikicréole image in 1 page
