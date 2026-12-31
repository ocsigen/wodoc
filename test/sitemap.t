`wodoc sitemap` writes the sitemap of a site made of several repositories, from
listings of their files with sizes, so that no page needs to be downloaded.
A listing has one `<size><TAB><path>` per line, as
`git ls-tree -r --format='%(objectsize)%x09%(path)'` prints, or as jq extracts
it from the GitHub trees API.

The site root: its index is given as the root URL, the redirection stubs (small
HTML files) and the 404 pages are left out, and so are the files that are not
HTML pages. A submodule, which git lists with `-` as its size, is skipped:

  $ printf '15199\tindex.html\n7713\tinstall.html\n328\thome/install.html\n' > root.lst
  $ printf '4000\t404.html\n4000\tblog/404.html\n2000\tcss/style.css\n' >> root.lst
  $ printf '\n12000\tblog/posts/a b.html\n-\tvendor/lib\n' >> root.lst

A project served under a prefix (surrounding slashes are ignored), with an
`index.html` in a subdirectory, a name to percent-encode, a page listed twice
and a page of exactly 1024 bytes, the default `--min-size`:

  $ printf '20000\tindex.html\n20000\tEliom/Content/index.html\n' > eliom.lst
  $ printf "9000\tprogrammer's-guide.html\n9000\tprogrammer's-guide.html\n" >> eliom.lst
  $ printf '9000\t\303\251t\303\251.html\n413\tserver-security.html\n' >> eliom.lst
  $ printf '1024\tsmall.html\n1023\tstub.html\n' >> eliom.lst

The GitHub API gives the path as it is, but git puts a path with unusual bytes
in double quotes. A listing written on Windows ends its lines with CRLF:

  $ printf '9000\t%s\n' '"caf\303\251 \"x\".html"' >> eliom.lst
  $ printf '9000\twindows.html\r\n' >> eliom.lst

A listing can also come from a pipe, and two listings can give the same URL:

  $ printf '9000\tdev/index.html\n' > other.lst
  $ cat other.lst | wodoc sitemap --base https://example.org/ --listing =root.lst \
  >   --listing /eliom/latest/=eliom.lst --listing eliom=/dev/stdin \
  >   --listing eliom=other.lst
  <?xml version="1.0" encoding="UTF-8"?>
  <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    <url><loc>https://example.org/</loc></url>
    <url><loc>https://example.org/blog/posts/a%20b.html</loc></url>
    <url><loc>https://example.org/eliom/dev/</loc></url>
    <url><loc>https://example.org/eliom/latest/</loc></url>
    <url><loc>https://example.org/eliom/latest/Eliom/Content/</loc></url>
    <url><loc>https://example.org/eliom/latest/caf%C3%A9%20%22x%22.html</loc></url>
    <url><loc>https://example.org/eliom/latest/programmer%27s-guide.html</loc></url>
    <url><loc>https://example.org/eliom/latest/small.html</loc></url>
    <url><loc>https://example.org/eliom/latest/windows.html</loc></url>
    <url><loc>https://example.org/eliom/latest/%C3%A9t%C3%A9.html</loc></url>
    <url><loc>https://example.org/install.html</loc></url>
  </urlset>

`--min-size` sets the size under which an HTML file is taken to be a
redirection stub:

  $ wodoc sitemap --base https://example.org --listing eliom=eliom.lst \
  >   --min-size 0 | grep -e security -e stub
    <url><loc>https://example.org/eliom/server-security.html</loc></url>
    <url><loc>https://example.org/eliom/stub.html</loc></url>

A listing with no page is most likely one that failed to be written: it gets
a warning. A sitemap must list at least one URL, so the command fails when no
listing has a page:

  $ : > empty.lst
  $ wodoc sitemap --base https://example.org --listing =root.lst \
  >   --listing x=empty.lst | grep -c '<loc>'
  wodoc sitemap: warning: empty.lst lists no page
  3
  $ wodoc sitemap --base https://example.org --listing x=empty.lst
  wodoc sitemap: warning: empty.lst lists no page
  wodoc sitemap: no page in the listings, and a sitemap needs one
  [1]

Errors name the faulty argument, or the line and what is wrong with it:

  $ printf '12\tok.html\nno size here\n' > bad.lst
  $ wodoc sitemap --base https://example.org --listing =bad.lst
  wodoc sitemap: bad.lst: line 2: expected <size><TAB><path>: "no size here"
  [1]
  $ printf '0x800\tpage.html\n' > hex.lst
  $ wodoc sitemap --base https://example.org --listing =hex.lst
  wodoc sitemap: hex.lst: line 1: expected a size in bytes before the tab: "0x800\tpage.html"
  [1]
  $ printf '12\t%s\n' '"a\q.html"' > quote.lst
  $ wodoc sitemap --base https://example.org --listing =quote.lst
  wodoc sitemap: quote.lst: line 1: bad git quoting in the path: "12\t\"a\\q.html\""
  [1]
  $ printf '12\t"a.html\n' > open.lst
  $ wodoc sitemap --base https://example.org --listing =open.lst
  wodoc sitemap: open.lst: line 1: bad git quoting in the path: "12\t\"a.html"
  [1]
  $ wodoc sitemap --base https://example.org --listing =missing.lst
  wodoc sitemap: missing.lst: No such file or directory
  [1]
  $ wodoc sitemap --base https://example.org --listing =.
  wodoc sitemap: .: Is a directory
  [1]
  $ wodoc sitemap --base https://example.org --listing root.lst
  wodoc sitemap: --listing root.lst: expected <url-path>=<file>
  [1]
  $ wodoc sitemap --base https://example.org --listing x=
  wodoc sitemap: --listing x=: expected <url-path>=<file>
  [1]
  $ wodoc sitemap --base https://example.org --listing =root.lst --min-size 0x400
  wodoc sitemap: --min-size 0x400: expected a number of bytes
  [1]
  $ wodoc sitemap --base https://example.org --listing =root.lst --size 1
  wodoc sitemap: unknown option --size
  [2]

Listings are read in the order given, so the first faulty one is reported:

  $ wodoc sitemap --base https://example.org --listing =bad.lst --listing =missing.lst
  wodoc sitemap: bad.lst: line 2: expected <size><TAB><path>: "no size here"
  [1]

`--base` is the URL of the site root, which may have a path:

  $ wodoc sitemap --base http://example.org/sub/ --listing =root.lst | grep install
    <url><loc>http://example.org/sub/install.html</loc></url>

It must be an http:// or https:// URL to which a path can be appended:

  $ wodoc sitemap --base example.org --listing =root.lst
  wodoc sitemap: --base example.org: expected an http:// or https:// URL
  [1]
  $ wodoc sitemap --base https:// --listing =root.lst
  wodoc sitemap: --base https://: expected a host after the scheme
  [1]
  $ wodoc sitemap --base 'https://example.org/?x=1' --listing =root.lst
  wodoc sitemap: --base https://example.org/?x=1: expected no query or fragment
  [1]
  $ wodoc sitemap --base 'https://example.org/a b' --listing =root.lst
  wodoc sitemap: --base https://example.org/a b: expected only the characters of a URL (RFC 3986)
  [1]

`--base` and at least one `--listing` are required:

  $ wodoc sitemap --listing =root.lst > /dev/null 2>&1
  [2]
  $ wodoc sitemap --base https://example.org > /dev/null 2>&1
  [2]

A sitemap holds at most 50,000 URLs:

  $ seq 50001 | awk '{ printf "2000\tp%d.html\n", $1 }' > big.lst
  $ wodoc sitemap --base https://example.org --listing =big.lst
  wodoc sitemap: 50001 pages, more than the 50000 a sitemap may list
  [1]

and URLs of at most 2048 bytes. Here the base and the slash take 20 bytes,
and the percent-encoded name 3 bytes per space plus 6 for `a.html`:

  $ awk 'BEGIN { printf "2000\t%674sa.html\n", "" }' > long.lst
  $ wodoc sitemap --base https://example.org --listing =long.lst | grep -c '<loc>'
  1
  $ awk 'BEGIN { printf "2000\t%674saa.html\n", "" }' > long.lst
  $ wodoc sitemap --base https://example.org --listing =long.lst 2> err
  [1]
  $ grep -o 'has .*' err
  has 2049 bytes, more than the 2048 a sitemap allows
