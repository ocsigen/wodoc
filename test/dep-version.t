A manual for an older release describes the APIs of that release's
dependencies, so its cross-project links must reach their docs for that
release, not the latest ones. `--dep-version <dir>=<version>` pins the version
directory of a hosted project; the others keep linking to `latest` (or `dev`
for a dev build).

  $ mkdir -p doc/manual
  $ cat > doc/manual/intro.mld <<'XEOF'
  > {0 Intro}
  > Build pages with {{!Eliom_content.Html.D}Html.D}, register them as in
  > {{!/eliom/page-"server-services"}the services chapter}, configure
  > {{!Ocsigen_server}the server} and read {{!/tyxml/page-index}TyXML}.
  > XEOF
  $ cat > doc/wodoc <<'XEOF'
  > (project demo)
  > (title Demo)
  > (url-prefix /demo)
  > (mld-package demo)
  > (flat)
  > (hosted
  >   (eliom         eliom         true   Eliom)
  >   (ocsigenserver ocsigenserver false  Ocsigen)
  >   (tyxml         tyxml         subdir))
  > XEOF

  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null \
  >   --dep-version eliom=12.1 --dep-version ocsigenserver=7.0 2>&1 \
  >   | grep '^wodoc:'
  [1]
  $ grep -o 'href="[^"]*/\(eliom\|ocsigenserver\|tyxml\)/[^"]*"' site/8.0/intro.html
  href="./../../eliom/12.1/eliom.server/Eliom_content/Html/D/index.html"
  href="./../../eliom/12.1/server-services.html"
  href="./../../ocsigenserver/7.0/Ocsigen_server/index.html"
  href="./../../tyxml/latest/tyxml/index.html"

The directory must be one a `(hosted ..)` project deploys in, and the version a
plain directory name:

  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-version elim=12.1
  wodoc build: --dep-version elim=12.1: elim is not the directory of a (hosted ..) project
  [1]
  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-version eliom=../12.1
  wodoc build: --dep-version eliom=../12.1: bad version "../12.1"
  [1]
  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-version eliom
  wodoc build: --dep-version eliom: expected <dir>=<version>
  [1]
  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-version =12.1
  wodoc build: --dep-version =12.1: expected <dir>=<version>
  [1]
  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null \
  >   --dep-version eliom=12.1 --dep-version eliom=13.0
  wodoc build: --dep-version eliom=13.0: eliom is pinned twice
  [1]

A pin also applies to a `dev` build, whose other links go to the `dev` docs:

  $ wodoc build --config doc/wodoc --out site/dev --label dev \
  >   --mld-dir doc/manual --nav /dev/null --dep-version eliom=12.1 2>/dev/null
  $ grep -o 'href="[^"]*/\(eliom\|ocsigenserver\|tyxml\)/[^"]*"' site/dev/intro.html
  href="./../../eliom/12.1/eliom.server/Eliom_content/Html/D/index.html"
  href="./../../eliom/12.1/server-services.html"
  href="./../../ocsigenserver/dev/Ocsigen_server/index.html"
  href="./../../tyxml/dev/tyxml/index.html"

`wodoc build` rejects an option it does not take and an option given last
without its value, so that a typo cannot drop a pin silently:

  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-versions eliom=12.1
  wodoc build: unknown option --dep-versions
  [2]
  $ wodoc build --config doc/wodoc --out site/8.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null --dep-version
  wodoc build: option --dep-version needs a value
  [2]
  $ wodoc build --config doc/wodoc --out site/8.0 --out site/9.0 --label 8.0 \
  >   --mld-dir doc/manual --nav /dev/null
  wodoc build: option --out given twice
  [2]
  $ wodoc build --config doc/wodoc --out site/8.0 extra
  wodoc build: unexpected argument extra
  [2]
  $ wodoc build --help 2>&1 | grep -c 'wodoc build --config'
  1
  $ wodoc build --config doc/wodoc --dep-version --out site/8.0
  wodoc build: option --dep-version needs a value
  [2]
