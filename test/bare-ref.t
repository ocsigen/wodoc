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

No marker where odoc reads plain text and would show it: the alternative text of an
image, and the tags that hold a text rather than a description:

  $ cat > text.mld <<'XEOF'
  > {{image!x.png}Alt {!Ot.Tip} and {{!Ot.Tip.type-t}tip}} then {!Ot.Tip}
  > {{video:https://example.org/x.mp4}Alt {b {!Ot.Tip}}} then {!Ot.Tip}
  > Write to me@author or {!Ot.Tip}
  > @author Me {!Ot.Tip}
  > @since 1.0 {!Ot.Tip}
  > @version 1.0 {!Ot.Tip}
  > @return a {!Ot.Tip}
  > XEOF
  $ wodoc preprocess text.mld
  {{image!x.png}Alt {!Ot.Tip} and {{!Ot.Tip.type-t}tip}} then {%html:<!--wodoc:ref-->%}{!Ot.Tip}
  {{video:https://example.org/x.mp4}Alt {b {!Ot.Tip}}} then {%html:<!--wodoc:ref-->%}{!Ot.Tip}
  Write to me@author or {%html:<!--wodoc:ref-->%}{!Ot.Tip}
  @author Me {!Ot.Tip}
  @since 1.0 {!Ot.Tip}
  @version 1.0 {!Ot.Tip}
  @return a {%html:<!--wodoc:ref-->%}{!Ot.Tip}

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
  > <span class="xref-unresolved styled big" title="Ot.Spinner" id="spin">spinner</span>
  > <a href="x.html"><span class="xref-unresolved styled" title="Ot.Spinner">spinner</span></a>
  > <span class="xref-unresolved styled" title="Stdlib.List" id="list">list</span>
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
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Spinner/index.html" class="styled"><code>Ot.Spinner</code></a> <code class="styled">Ot.Spinner</code>
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Spinner/index.html" class="styled big" id="spin">spinner</a>
  <a href="x.html"><span class="styled">spinner</span></a>
  <span class="xref-unresolved styled" title="Stdlib.List" id="list">list</span>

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
  > Inline code: [Ot.Drawer]. Styled: {%wodoc:@ class=k%}{!Ot.Form},
  > {%wodoc:@ class=k id=form%}{{!Ot.Form}forms}.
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
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Form/index.html" class="k"><code>Ot.Form</code>
  $ grep -oE '<a [^>]*>forms' site/dev/intro.html
  <a href="./../../ocsigen-toolkit/dev/ocsigen-toolkit.server/Ot/Form/index.html" class="k" id="form">forms
  $ grep -c 'wodoc-ref\|wodoc:ref' site/dev/intro.html site/dev/intro.md
  site/dev/intro.html:0
  site/dev/intro.md:0
  [1]
