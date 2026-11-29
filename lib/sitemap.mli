(** A sitemap (sitemaps.org protocol) of the pages of a published site, built
    from listings of its files with their sizes, so that no page needs to be
    read: the site can be made of several repositories, listed without being
    downloaded. *)

val parse_listing : string -> ((int * string) list, string) result
(** [parse_listing s] reads a listing of files: one per line, as
    [<size><TAB><path>], with the size in bytes and the path relative to the
    root of the listing. This is what
    [git ls-tree -r --format='%(objectsize)%x09%(path)'] prints, and what jq
    can extract from the GitHub trees API. A path in double quotes is unquoted
    as git quotes a path with unusual bytes (C escapes, octal [\ooo] for the
    bytes outside ASCII). A carriage return ending a line is ignored, and so
    are empty lines. The error names the first malformed line. *)

val pages : min_size:int -> (string * (int * string) list) list -> string list
(** [pages ~min_size listings] is the sorted, duplicate-free URL paths of the
    pages of [listings]. Each listing is a pair [(prefix, files)], where
    [prefix] is the URL path its root is served at, such as ["eliom/latest"],
    or [""] for the site root (surrounding slashes are ignored). A page is a
    file whose name ends with [.html], other than [404.html], of at least
    [min_size] bytes: smaller files are taken to be redirection stubs. A page
    named [index.html] is given as its directory, with a trailing slash
    (["eliom/latest/"], or [""] for the root). *)

val max_urls : int
(** [max_urls] is the number of URLs a sitemap may hold at most (50000). *)

val render : base:string -> string list -> string
(** [render ~base paths] is the sitemap XML document that lists, for each path
    of [paths] in order, the URL [base ^ "/" ^ path], with the trailing slashes
    of [base] removed and the bytes of [path] other than ASCII letters, digits,
    [-], [.], [_], [~] and [/] percent-encoded. *)
