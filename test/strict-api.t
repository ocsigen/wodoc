The build checks the references of every page, those of the API too. Here is an odoc
tree with one library, `demo.server`:

  $ page () {
  >   mkdir -p "html/demo/$(dirname "$1")"
  >   file=$1; shift
  >   printf '<html><body><header class="odoc-preamble"><h1>T</h1></header><div class="odoc-content">' > "html/demo/$file"
  >   for ref; do
  >     printf '<span class="xref-unresolved" title="%s">x</span>\n' "$ref" >> "html/demo/$file"
  >   done
  >   echo '</div></body></html>' >> "html/demo/$file"
  > }
  $ mkdir doc
  $ cat > doc/wodoc <<'XEOF'
  > (project demo)
  > (title Demo)
  > (url-prefix /demo)
  > (markdown false)
  > (landing index.html)
  > (variants
  >   (variant server (lib demo.server) (indexdoc none) (heading "Server API") (wrapper Demo)))
  > XEOF
  $ page index.html

On a manual page, a page that does not exist is an error, however it is named. The
index of a directory is such a page, and so is one whose name starts with a capital:

  $ page intro.html gone ./gone //gone /nopkg/x
  $ page guide/index.html gone-too
  $ page README.html ./gone
  $ page Guides/start.html //gone

The page of a module can hold references that come from a signature of another
package, included there: a page of that package, or a value or type odoc could not
reach (what the standard library's functors document: `key`, `elt` in an applied
`Map.Make`). They are not ours. An error is a reference that names a page of this
manual (here with a section that leads nowhere) or this project:

  $ page demo.server/Demo/index.html key ./types //services/types.x /nopkg/x index.x //index.x //other/start Stdlib.List
  $ page demo.server/Demo/Sub/index.html intro.x ./intro.x //intro.x //Guides/start.x /demo/gone

A list of modules repeats the synopsis of each one, and odoc resolves the references
of a synopsis on the page of the module only, not in the copy. The rest of the page
counts:

  $ cat > html/demo/demo.server/index.html <<'XEOF'
  > <html><body><header class="odoc-preamble"><h1>T</h1></header><div class="odoc-content">
  > <ul class="modules"><li><a href="Demo/index.html"><code>Demo</code></a> <span class="synopsis">A <span class="k">nested</span> <span class="xref-unresolved" title="copied">t</span></span></li></ul>
  > <span class="xref-unresolved" title="gone-from-index">x</span>
  > </div></body></html>
  > XEOF

  $ wodoc build --config doc/wodoc --src html/demo --out out/dev \
  >   --menu /dev/null --label dev --strict-refs 2>&1 | grep '^wodoc:'
  wodoc: Guides/start.html: unresolved reference: //gone
  wodoc: README.html: unresolved reference: ./gone
  wodoc: demo.server/Demo/Sub/index.html: unresolved reference: intro.x, ./intro.x, //intro.x, //Guides/start.x, /demo/gone
  wodoc: demo.server/index.html: unresolved reference: gone-from-index
  wodoc: guide/index.html: unresolved reference: gone-too
  wodoc: intro.html: unresolved reference: gone, ./gone, //gone, /nopkg/x
  wodoc: 13 unresolved references in 6 pages
  $ grep -c 'title="copied"' out/dev/demo.server/index.html
  1
