A reference can name its library, in odoc's own syntax: `{!/eliom.client/Eliom}`.
The preprocessor puts the library in the marker of the reference, with or without
a label. A path to a page names a package, not a library. As a module, unlike a
page, starts with an uppercase letter, `/eliom/README` is taken for one: write
`/eliom/page-README`. What cannot be the name of a library gets a plain marker:

  $ cat > refs.mld <<'XEOF'
  > {0 Refs}
  > 
  > A {!/eliom.client/Eliom.Client.onload}, a {{!/eliom.client/Eliom.Bus.type-t}bus},
  > a {{!type:/eliom.client/Eliom.Bus.t}bus}, a {!/lwt.unix/module-Lwt_unix},
  > a {!/eliom/page-README}, a {!/eliom/README}, a {!/my+lib/Mod.x},
  > a {!/eliom/Guides/page-intro}.
  > XEOF
  $ wodoc preprocess refs.mld | tee once.mld
  {0 Refs}
  
  A {%html:<!--wodoc:ref /eliom.client-->%}{!/eliom.client/Eliom.Client.onload}, a {%html:<!--wodoc:ref type /eliom.client-->%}{{!/eliom.client/Eliom.Bus.type-t}bus},
  a {%html:<!--wodoc:ref type /eliom.client-->%}{{!type:/eliom.client/Eliom.Bus.t}bus}, a {%html:<!--wodoc:ref /lwt.unix-->%}{!/lwt.unix/module-Lwt_unix},
  a {%html:<!--wodoc:ref-->%}{!/eliom/page-README}, a {%html:<!--wodoc:ref /eliom-->%}{!/eliom/README}, a {%html:<!--wodoc:ref-->%}{!/my+lib/Mod.x},
  a {%html:<!--wodoc:ref-->%}{!/eliom/Guides/page-intro}.
  $ wodoc preprocess once.mld | diff once.mld -

  $ cat > odoc.html <<'XEOF'
  > <!--wodoc:ref /eliom.client--><code>/eliom.client/Eliom.Client</code>
  > <!--wodoc:ref type /eliom.client--><span class="xref-unresolved" title="/eliom.client/Eliom.Bus.t">bus</span>
  > <!--wodoc:ref /eliom.client--><a href="x.html"><code>Eliom.Client</code></a>
  > <!--wodoc:ref--><code>/eliom/README</code>
  > XEOF
  $ wodoc render odoc.html
  <!--wodoc-ref:/eliom.client--><code>Eliom.Client</code>
  <!--wodoc-ref:type /eliom.client--><span class="xref-unresolved" title="/eliom.client/Eliom.Bus.t">bus</span>
  <!--wodoc-ref:/eliom.client--><a href="x.html"><code>Eliom.Client</code></a>
  <!--wodoc-ref:--><code>/eliom/README</code>

The link goes to that library, whatever the variant of the page. A library belongs
to the package its name starts with, so this also reaches the modules that the
name of no package announces (`Lwt_unix`):

  $ cat > resolve.sh <<'XEOF'
  > cat > page.html
  > wodoc resolve-refs --relroot ../.. --self tuto \
  >   --hosted eliom=eliom:multilib:Eliom \
  >   --hosted ocsigen-toolkit=ocsigen-toolkit:multilib:Ot \
  >   --hosted ocsigenserver=ocsigenserver:root:Ocsigen --hosted js_of_ocaml=js_of_ocaml:subdir: \
  >   --hosted lwt=lwt:subdir: "$@" page.html
  > cat page.html
  > XEOF
  $ cat > lib.html <<'XEOF'
  > <!--wodoc-ref:/eliom.client--><code>Eliom.Client.onload</code>
  > <!--wodoc-ref:type /eliom.client--><span class="xref-unresolved" title="/eliom.client/Eliom.Bus.t">bus</span>
  > <!--wodoc-ref:/eliom.server--><code>Eliom.Client</code>
  > <!--wodoc-ref:/lwt.unix--><code>Lwt_unix.sleep</code>
  > <!--wodoc-ref:/js_of_ocaml-lwt--><code>Js_of_ocaml_lwt.Lwt_js_events</code>
  > <!--wodoc-ref:/ocsigenserver.baselib--><code>Ocsigen_base.Cache</code>
  > <!--wodoc-ref:/ppxlib.ast--><code>Ppxlib_ast</code>
  > XEOF
  $ sh resolve.sh < lib.html
  <a href="../../eliom/latest/eliom.client/Eliom/Client/index.html#val-onload"><code>Eliom.Client.onload</code></a>
  <a href="../../eliom/latest/eliom.client/Eliom/Bus/index.html#type-t">bus</a>
  <a href="../../eliom/latest/eliom.server/Eliom/Client/index.html"><code>Eliom.Client</code></a>
  <a href="../../lwt/latest/lwt/Lwt_unix/index.html#val-sleep"><code>Lwt_unix.sleep</code></a>
  <a href="../../js_of_ocaml/latest/js_of_ocaml-lwt/Js_of_ocaml_lwt/Lwt_js_events/index.html"><code>Js_of_ocaml_lwt.Lwt_js_events</code></a>
  <a href="../../ocsigenserver/latest/Ocsigen_base/Cache/index.html"><code>Ocsigen_base.Cache</code></a>
  <!--wodoc-ref:/ppxlib.ast--><code>Ppxlib_ast</code>
  $ sh resolve.sh --side client < lib.html | sed -n 3p
  <a href="../../eliom/latest/eliom.server/Eliom/Client/index.html"><code>Eliom.Client</code></a>

odoc prints a manual page the same way. The marker of a reference to a page has no
library, and without a marker only a dot tells, since no package has one in its
name:

  $ sh resolve.sh <<'XEOF'
  > <!--wodoc-ref:--><code>/eliom/README</code>
  > <span class="xref-unresolved" title="/eliom/README">readme</span>
  > <span class="xref-unresolved" title="/eliom.client/Eliom.Client">client</span>
  > XEOF
  <a href="../../eliom/latest/README.html"><code>/eliom/README</code></a>
  <a href="../../eliom/latest/README.html">readme</a>
  <a href="../../eliom/latest/eliom.client/Eliom/Client/index.html">client</a>

When odoc_driver resolves a reference that names its library, its remap drops the
library from the address: only the marker still knows it.

  $ sh resolve.sh <<'XEOF'
  > <!--wodoc-ref:/eliom.client--><a href="https://ocaml.org/p/eliom/13.0.0/doc/Eliom/Client/index.html#val-onload"><code>Eliom.Client.onload</code></a>
  > <a href="https://ocaml.org/p/eliom/13.0.0/doc/Eliom/Service/index.html"><code>Eliom.Service</code></a>
  > <!--wodoc-ref:/eliom.client--><a href="https://ocaml.org/p/tyxml/4.6.0/doc/Html_types/index.html">types</a>
  > XEOF
  <a href="../../eliom/latest/eliom.client/Eliom/Client/index.html#val-onload"><code>Eliom.Client.onload</code></a>
  <a href="../../eliom/latest/eliom.server/Eliom/Service/index.html"><code>Eliom.Service</code></a>
  <!--wodoc-ref:/eliom.client--><a href="https://ocaml.org/p/tyxml/4.6.0/doc/Html_types/index.html">types</a>

A sibling package can be named too:

  $ cat > siblings.html <<'XEOF'
  > <!--wodoc-ref:/lwt_react--><code>Lwt_react.S</code>
  > XEOF
  $ wodoc resolve-refs --base .. --sibling Lwt_react=lwt_react/Lwt_react \
  >   siblings.html
  $ cat siblings.html
  <a href="../lwt_react/Lwt_react/S/index.html"><code>Lwt_react.S</code></a>

A whole build: the page shows the module without its library everywhere, down to
its title, the list of its sections and its Markdown twin, and no marker is left.

  $ mkdir -p doc/manual
  $ cat > doc/manual/intro.mld <<'XEOF'
  > {0 About {!/eliom.client/Eliom}}
  > 
  > {1:client With {!/eliom.client/Eliom.Client}}
  > 
  > Call {!/eliom.client/Eliom.Client.onload}, on a {{!/eliom.client/Eliom.Bus.type-t}bus}.
  > Not hosted: {!/ppxlib.ast/Ppxlib_ast}.
  > XEOF
  $ cat > doc/wodoc <<'XEOF'
  > (project demo)
  > (title Demo)
  > (url-prefix /demo)
  > (mld-package demo)
  > (flat)
  > (hosted (eliom eliom multilib Eliom))
  > XEOF
  $ wodoc build --config doc/wodoc --out site/dev --label dev \
  >   --mld-dir doc/manual --nav /dev/null --strict-refs 2>&1 | grep '^wodoc:'
  wodoc: 1 reference into a dependency this site does not host in 1 page
  $ grep '<title>' site/dev/intro.html
    <title>About Eliom — Demo</title>
  $ grep -oE '(<a [^>]*>)?(With )?<code>[^<]*</code>|<a [^>]*>bus|<a href="#client">[^/]*/a>' site/dev/intro.html
  <a href="#client">With Eliom.Client</a>
  <a href="./../../eliom/dev/eliom.client/Eliom/index.html"><code>Eliom</code>
  <a href="./../../eliom/dev/eliom.client/Eliom/Client/index.html"><code>Eliom.Client</code>
  <a href="./../../eliom/dev/eliom.client/Eliom/Client/index.html#val-onload"><code>Eliom.Client.onload</code>
  <a href="./../../eliom/dev/eliom.client/Eliom/Bus/index.html#type-t">bus
  <code>Ppxlib_ast</code>
  $ grep Eliom site/dev/intro.md
  # About `Eliom`
  ## With `Eliom.Client`
  Call `Eliom.Client.onload`, on a `bus`. Not hosted: `Ppxlib_ast`.
  $ grep -c 'wodoc-ref\|wodoc:ref' site/dev/intro.html site/dev/intro.md
  site/dev/intro.html:0
  site/dev/intro.md:0
  [1]
