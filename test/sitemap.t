`wodoc sitemap` writes the sitemap of a site made of several repositories, from
listings of their files with sizes (one `<size><TAB><path>` per line, as
`git ls-tree -r --format='%(objectsize)%x09%(path)'` prints), so that no page
needs to be downloaded.

The site root: its index is given as the root URL, the redirection stubs (small
HTML files) and the 404 page are left out, and so are the files that are not
HTML pages:

  $ printf '15199\tindex.html\n7713\tinstall.html\n328\thome/install.html\n' > root.lst
  $ printf '4000\t404.html\n2000\tcss/style.css\n\n12000\tblog/posts/a b.html\n' >> root.lst

A project served under a prefix (surrounding slashes are ignored), with an
`index.html` in a subdirectory, a name to percent-encode and a page listed
twice:

  $ printf '20000\tindex.html\n20000\tEliom/Content/index.html\n' > eliom.lst
  $ printf "9000\tprogrammer's-guide.html\n9000\tprogrammer's-guide.html\n" >> eliom.lst
  $ printf '9000\t\303\251t\303\251.html\n413\tserver-security.html\n' >> eliom.lst

git puts a path with unusual bytes in quotes (the GitHub API does not, see
above), and a listing written on Windows ends its lines with CRLF:

  $ printf '9000\t%s\n' '"caf\303\251 \"x\".html"' >> eliom.lst
  $ printf '9000\twindows.html\r\n' >> eliom.lst

  $ wodoc sitemap --base https://example.org/ --listing =root.lst \
  >   --listing /eliom/latest/=eliom.lst
  <?xml version="1.0" encoding="UTF-8"?>
  <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    <url><loc>https://example.org/</loc></url>
    <url><loc>https://example.org/blog/posts/a%20b.html</loc></url>
    <url><loc>https://example.org/eliom/latest/</loc></url>
    <url><loc>https://example.org/eliom/latest/Eliom/Content/</loc></url>
    <url><loc>https://example.org/eliom/latest/caf%C3%A9%20%22x%22.html</loc></url>
    <url><loc>https://example.org/eliom/latest/programmer%27s-guide.html</loc></url>
    <url><loc>https://example.org/eliom/latest/windows.html</loc></url>
    <url><loc>https://example.org/eliom/latest/%C3%A9t%C3%A9.html</loc></url>
    <url><loc>https://example.org/install.html</loc></url>
  </urlset>

`--min-size` sets the size under which an HTML file is taken to be a
redirection stub (1024 bytes by default):

  $ wodoc sitemap --base https://example.org --listing eliom=eliom.lst \
  >   --min-size 0 | grep security
    <url><loc>https://example.org/eliom/server-security.html</loc></url>

Errors name the faulty argument or line:

  $ printf '12\tok.html\nno size here\n' > bad.lst
  $ wodoc sitemap --base https://example.org --listing =bad.lst
  wodoc sitemap: bad.lst: line 2: expected <size><TAB><path>, got "no size here"
  [1]
  $ wodoc sitemap --base https://example.org --listing =missing.lst
  wodoc sitemap: missing.lst: No such file or directory
  [1]
  $ wodoc sitemap --base https://example.org --listing root.lst
  wodoc sitemap: --listing root.lst: expected <url-path>=<file>
  [1]
  $ wodoc sitemap --base https://example.org --listing =root.lst --min-size big
  wodoc sitemap: --min-size big: expected a number of bytes
  [1]
  $ wodoc sitemap --base https://example.org --listing =root.lst --size 1
  wodoc sitemap: unknown option --size
  [2]
  $ printf '0x800\tpage.html\n' > hex.lst
  $ wodoc sitemap --base https://example.org --listing =hex.lst
  wodoc sitemap: hex.lst: line 1: expected <size><TAB><path>, got "0x800\tpage.html"
  [1]
  $ wodoc sitemap --base https://example.org --listing =root.lst --min-size -1
  wodoc sitemap: --min-size -1: expected a number of bytes
  [1]
  $ wodoc sitemap --base example.org --listing =root.lst
  wodoc sitemap: --base example.org: expected an http:// or https:// URL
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
