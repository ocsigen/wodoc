(** A sitemap (sitemaps.org protocol) of the pages of a published site, built
    from listings of its files with their sizes, so that no page needs to be
    read: the site can be made of several repositories, listed without being
    downloaded. *)

val parse_size : string -> int option
(** [parse_size s] is the number [s] writes in decimal digits, or [None] if [s]
    is empty, holds anything else, such as a sign or a [0x] prefix, or is too
    large for an [int]. *)

val parse_listing : string -> ((int * string) list, string) result
(** [parse_listing s] reads a listing of files: one per line, as
    [<size><TAB><path>], with the size in bytes and the path relative to the
    root of the listing. This is what
    [git ls-tree -r --format='%(objectsize)%x09%(path)'] prints, and what jq
    can extract from the GitHub trees API.
    - A path in double quotes, as git writes a path with unusual bytes, is
      unquoted: C escapes, and octal [\ooo] for the other bytes.
    - A line whose size is [-] is skipped: it is a git submodule, which has no
      size.
    - A carriage return ending a line is ignored, and so are empty lines.

    The error names the first malformed line and what is wrong with it. *)

val pages : min_size:int -> (string * (int * string) list) list -> string list
(** [pages ~min_size listings] is the sorted, duplicate-free URL paths of the
    pages of [listings]. Each listing is a pair [(prefix, files)], where
    [prefix] is the URL path its root is served at, such as ["eliom/latest"],
    or [""] for the site root (surrounding slashes are ignored). A page is a
    file whose name ends with [.html], other than [404.html], of at least
    [min_size] bytes: smaller files are taken to be redirection stubs. A page
    named [index.html] is given as its directory, with a trailing slash
    (["eliom/latest/"], or [""] for the root). *)

val check_base : string -> (string, string) result
(** [check_base b] is [Ok b'], [b'] being [b] without its trailing slashes, if
    [b] is an [http://] or [https://] URL with a host, made of the characters
    of RFC 3986 only, and with no query or fragment, so that a path can be
    appended to it. Otherwise it is an error that says what is wrong. *)

val max_urls : int
(** [max_urls] is the number of URLs a sitemap may hold at most (50000). *)

val max_url_length : int
(** [max_url_length] is the length of a URL a sitemap may hold at most (2048
    bytes). *)

val url : base:string -> string -> string
(** [url ~base path] is the URL [base ^ "/" ^ path], with the trailing slashes
    of [base] removed and the bytes of [path] other than ASCII letters, digits,
    [-], [.], [_], [~] and [/] percent-encoded. *)

val render : base:string -> string list -> string
(** [render ~base paths] is the sitemap XML document that lists, for each path
    of [paths] in order, the URL [url ~base path]. A sitemap must list at least
    one URL: [paths] should not be empty. *)
