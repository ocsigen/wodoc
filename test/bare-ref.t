odoc renders a reference it cannot resolve and that has no label exactly like
inline code: `{!Ot.Spinner}` and `[Ot.Spinner]` both give
`<code>Ot.Spinner</code>`. The preprocessor puts a marker before such a
reference, to tell them apart. A list of modules is not a reference:

  $ cat > refs.mld <<'XEOF'
  > {0 Refs}
  > 
  > A {!Ot.Spinner}, a [Ot.Spinner], a {{!Ot.Spinner}spinner}, a {!/eliom/page-intro}.
  > 
  > {!modules: Ot.Spinner Ot.Popup}
  > XEOF
  $ wodoc preprocess refs.mld | tee once.mld
  {0 Refs}
  
  A {%html:<!--wodoc:ref-->%}{!Ot.Spinner}, a [Ot.Spinner], a {{!Ot.Spinner}spinner}, a {%html:<!--wodoc:ref-->%}{!/eliom/page-intro}.
  
  {!modules: Ot.Spinner Ot.Popup}
  $ wodoc preprocess once.mld | diff once.mld -

The rendering pass passes it to the resolver:

  $ cat > odoc.html <<'XEOF'
  > <!--wodoc:ref--><code>A</code> <!--wodoc:ref Bad words--><code>B</code>
  > XEOF
  $ wodoc render odoc.html
  <!--wodoc-ref:--><code>A</code> <!--wodoc:unknown:ref--><code>B</code>

Only a marked `<code>` is a link into another project, never inline code. What
the site does not host stays as it is:

  $ cat > resolve.sh <<'XEOF'
  > cat > page.html
  > wodoc resolve-refs --relroot ../.. --self tuto \
  >   --hosted eliom=eliom:multilib:Eliom \
  >   --hosted ocsigen-toolkit=ocsigen-toolkit:multilib:Ot \
  >   --hosted lwt=lwt:subdir: "$@" page.html
  > cat page.html
  > XEOF
  $ sh resolve.sh <<'XEOF'
  > <!--wodoc-ref:--><code>Ot.Spinner</code>
  > <code>Ot.Spinner</code>
  > <!--wodoc-ref:--><code>Ot.Popup.confirm</code>
  > <!--wodoc-ref:type--><code>Eliom.Bus.t</code>
  > <!--wodoc-ref:--><code>val
  > Eliom.Bus.create</code>
  > <!--wodoc-ref:val--><code>Lwt.((&gt;&gt;=))</code>
  > <!--wodoc-ref:--><code>/eliom/intro</code>
  > <!--wodoc-ref:--><code>Stdlib.List</code>
  > <a href="x.html">In a link: <!--wodoc-ref:--><code>Ot.Spinner</code></a>
  > <!--wodoc-ref:--><code class="styled">Ot.Spinner</code> <code class="styled">Ot.Spinner</code>
  > XEOF
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Spinner/index.html"><code>Ot.Spinner</code></a>
  <code>Ot.Spinner</code>
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Popup/index.html#val-confirm"><code>Ot.Popup.confirm</code></a>
  <a href="../../eliom/latest/eliom.server/Eliom/Bus/index.html#type-t"><code>Eliom.Bus.t</code></a>
  <a href="../../eliom/latest/eliom.server/Eliom/Bus/index.html#val-create"><code>val
  Eliom.Bus.create</code></a>
  <a href="../../lwt/latest/lwt/Lwt/index.html#val-(&gt;&gt;=)"><code>Lwt.((&gt;&gt;=))</code></a>
  <a href="../../eliom/latest/intro.html"><code>/eliom/intro</code></a>
  <!--wodoc-ref:--><code>Stdlib.List</code>
  <a href="x.html">In a link: <code>Ot.Spinner</code></a>
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Spinner/index.html"><code class="styled">Ot.Spinner</code></a> <code class="styled">Ot.Spinner</code>

A whole build: the reference is a link wherever it stands (but in the list of the
page's sections, whose entries are links already), inline code is not, and no
marker is left in the page or in its Markdown twin.

  $ mkdir -p doc/manual
  $ cat > doc/manual/intro.mld <<'XEOF'
  > {0 Intro}
  > 
  > {1:spin With {!Ot.Spinner}}
  > 
  > - an item with {!Ot.Tip}
  > 
  > {t | a |
  >    |---|
  >    | {!Ot.Popup} | }
  > 
  > Inline code: [Ot.Drawer]. Styled: {%wodoc:@ class=k%}{!Ot.Form}.
  > XEOF
  $ cat > doc/wodoc <<'XEOF'
  > (project demo)
  > (title Demo)
  > (url-prefix /demo)
  > (mld-package demo)
  > (flat)
  > (hosted (ocsigen-toolkit ocsigen-toolkit multilib Ot))
  > XEOF
  $ wodoc build --config doc/wodoc --out site/dev --label dev \
  >   --mld-dir doc/manual --nav /dev/null --strict-refs 2>&1 | grep '^wodoc:'
  [1]
  $ grep -oE '(<a [^>]*>)?(With )?<code[^>]*>[^<]*</code>|<a href="#spin">[^/]*/a>' site/dev/intro.html
  <a href="#spin">With Ot.Spinner</a>
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Spinner/index.html"><code>Ot.Spinner</code>
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Tip/index.html"><code>Ot.Tip</code>
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Popup/index.html"><code>Ot.Popup</code>
  <code>Ot.Drawer</code>
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Form/index.html"><code class="k">Ot.Form</code>
  $ grep -c 'wodoc-ref\|wodoc:ref' site/dev/intro.html site/dev/intro.md
  site/dev/intro.html:0
  site/dev/intro.md:0
  [1]
