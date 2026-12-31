odoc renders a reference it cannot resolve and that has a label as a span, whose
title is the path of its target. The label can hold any inline markup, which the
link keeps as it is:

  $ cat > resolve.sh <<'XEOF'
  > cat > page.html
  > wodoc resolve-refs --relroot ../.. --self tuto \
  >   --hosted eliom=eliom:multilib:Eliom \
  >   --hosted ocsigen-toolkit=ocsigen-toolkit:multilib:Ot \
  >   --hosted lwt=lwt:subdir: "$@" page.html
  > cat page.html
  > XEOF
  $ sh resolve.sh <<'XEOF'
  > <span class="xref-unresolved" title="Ot.Spinner"><code>Ot.Spinner</code></span>
  > <span class="xref-unresolved" title="Lwt.bind">a &amp; <span class="k">b</span> <b>c</b></span> <span>d</span>
  > XEOF
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Spinner/index.html"><code>Ot.Spinner</code></a>
  <a href="../../lwt/latest/lwt/Lwt/index.html#val-bind">a &amp; <span class="k">b</span> <b>c</b></a> <span>d</span>

An operator is one component, whose dots separate nothing. odoc doubles its
parentheses when the source tagged it (`val-(>>=)`), but not in the anchor:

  $ sh resolve.sh <<'XEOF'
  > <span class="xref-unresolved" title="Lwt.(&gt;&gt;=)">bind</span>
  > <!--wodoc-ref:val--><span class="xref-unresolved" title="Lwt.((&gt;&gt;=))">bind</span>
  > <span class="xref-unresolved" title="Lwt.Infix.(+.)">plus</span>
  > XEOF
  <a href="../../lwt/latest/lwt/Lwt/index.html#val-(&gt;&gt;=)">bind</a>
  <a href="../../lwt/latest/lwt/Lwt/index.html#val-(&gt;&gt;=)">bind</a>
  <a href="../../lwt/latest/lwt/Lwt/Infix/index.html#val-(+.)">plus</a>

A lowercase name before the last one is a type, not a module: what follows is one
of its constructors or fields.

  $ sh resolve.sh <<'XEOF'
  > <span class="xref-unresolved" title="Eliom.Service.t.Foo">constructor</span>
  > <span class="xref-unresolved" title="Eliom.Service.t.x">field</span>
  > XEOF
  <a href="../../eliom/latest/eliom.server/Eliom/Service/index.html#type-t.Foo">constructor</a>
  <a href="../../eliom/latest/eliom.server/Eliom/Service/index.html#type-t.x">field</a>

In a link, such as a card around a whole block, a reference is only text, since
HTML does not nest links. One that leads nowhere stays there for the lint. A code
block is not touched:

  $ sh resolve.sh <<'XEOF'
  > <a class="card" href="spin.html"><h2>On <span class="xref-unresolved" title="Ot.Tip"><b>tips</b></span></h2>
  > <span class="xref-unresolved" title="gone">gone</span></a>
  > <pre><span class="xref-unresolved" title="Ot.Tip">tips</span></pre>
  > <span class="xref-unresolved" title="Ot.Tip">tips</span>
  > XEOF
  <a class="card" href="spin.html"><h2>On <b>tips</b></h2>
  <span class="xref-unresolved" title="gone">gone</span></a>
  <pre><span class="xref-unresolved" title="Ot.Tip">tips</span></pre>
  <a href="../../ocsigen-toolkit/latest/ocsigen-toolkit.server/Ot/Tip/index.html">tips</a>

All the same for a sibling package. Its name in inline code is a link too, but not
inside another one, nor in a code block:

  $ cat > siblings.html <<'XEOF'
  > <code>Lwt_react.S.map</code>
  > <code>Lwt_react.S = x</code>
  > <span class="xref-unresolved" title="Lwt_react.S"><code>Lwt_react.S</code></span>
  > <a href="Lwt_react/index.html"><code>Lwt_react</code></a>
  > <a href="x.html">see <b><code>Lwt_react</code></b></a>
  > <pre><code>Lwt_react</code></pre>
  > <a href="x.html"><pre>let x = 1</pre> see <code>Lwt_react</code></a>
  > XEOF
  $ wodoc resolve-refs --base .. --sibling Lwt_react=lwt_react/Lwt_react \
  >   siblings.html
  $ cat siblings.html
  <a href="../lwt_react/Lwt_react/S/index.html#val-map"><code>Lwt_react.S.map</code></a>
  <code>Lwt_react.S = x</code>
  <a href="../lwt_react/Lwt_react/S/index.html"><code>Lwt_react.S</code></a>
  <a href="Lwt_react/index.html"><code>Lwt_react</code></a>
  <a href="x.html">see <b><code>Lwt_react</code></b></a>
  <pre><code>Lwt_react</code></pre>
  <a href="x.html"><pre>let x = 1</pre> see <code>Lwt_react</code></a>
