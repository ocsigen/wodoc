let parse_size s =
  if s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s
  then int_of_string_opt s
  else None

(* git puts a path with unusual bytes in double quotes, with C escapes, and the
   other unusual bytes as three-digit octal escapes (see core.quotePath). *)
let unquote_git s =
  let n = String.length s in
  (* the index of the closing quote *)
  let last = n - 1 in
  let b = Buffer.create n in
  let is_octal i = i < last && s.[i] >= '0' && s.[i] <= '7' in
  let octal i = Char.code s.[i] - Char.code '0' in
  let rec go i =
    if i = last
    then Some (Buffer.contents b)
    else
      match s.[i] with
      | '"' -> None
      | '\\' when i + 1 < last -> (
          let escaped c =
            Buffer.add_char b c;
            go (i + 2)
          in
          match s.[i + 1] with
          | 'a' -> escaped '\007'
          | 'b' -> escaped '\b'
          | 't' -> escaped '\t'
          | 'n' -> escaped '\n'
          | 'v' -> escaped '\011'
          | 'f' -> escaped '\012'
          | 'r' -> escaped '\r'
          | ('"' | '\\') as c -> escaped c
          | '0' .. '3' when is_octal (i + 2) && is_octal (i + 3) ->
              Buffer.add_char b
                (Char.chr
                   ((octal (i + 1) * 64) + (octal (i + 2) * 8) + octal (i + 3)));
              go (i + 4)
          | _ -> None)
      | '\\' -> None
      | c ->
          Buffer.add_char b c;
          go (i + 1)
  in
  if n >= 2 && s.[last] = '"' then go 1 else None

(* [Ok None] for a line to skip *)
let parse_line line =
  match String.index_opt line '\t' with
  | None -> Error "expected <size><TAB><path>"
  | Some i -> (
      let size = String.sub line 0 i
      and path = String.sub line (i + 1) (String.length line - i - 1) in
      let path =
        if String.starts_with ~prefix:"\"" path
        then unquote_git path
        else Some path
      in
      match size, parse_size size, path with
      | "-", _, _ -> Ok None
      | _, None, _ -> Error "expected a size in bytes before the tab"
      | _, _, None -> Error "bad git quoting in the path"
      | _, _, Some "" -> Error "empty path"
      | _, Some size, Some path -> Ok (Some (size, path)))

let parse_listing s =
  let rec go n acc = function
    | [] -> Ok (List.rev acc)
    | line :: rest -> (
        (* a listing written on Windows ends its lines with CRLF *)
        let line =
          if String.ends_with ~suffix:"\r" line
          then String.sub line 0 (String.length line - 1)
          else line
        in
        if line = ""
        then go (n + 1) acc rest
        else
          match parse_line line with
          | Ok None -> go (n + 1) acc rest
          | Ok (Some e) -> go (n + 1) (e :: acc) rest
          | Error why -> Error (Printf.sprintf "line %d: %s: %S" n why line))
  in
  go 1 [] (String.split_on_char '\n' s)

let rec drop_trailing_slashes s =
  if String.ends_with ~suffix:"/" s
  then drop_trailing_slashes (String.sub s 0 (String.length s - 1))
  else s

let rec drop_leading_slashes s =
  if String.starts_with ~prefix:"/" s
  then drop_leading_slashes (String.sub s 1 (String.length s - 1))
  else s

let is_page ~min_size (size, path) =
  let name = Filename.basename path in
  Filename.check_suffix name ".html" && name <> "404.html" && size >= min_size

(* An [index.html] is served for its directory: give that URL, the one the
   site links to. *)
let url_path prefix path =
  let path =
    if Filename.basename path = "index.html"
    then String.sub path 0 (String.length path - String.length "index.html")
    else path
  in
  match drop_leading_slashes (drop_trailing_slashes prefix) with
  | "" -> path
  | p -> p ^ "/" ^ path

let pages ~min_size listings =
  List.concat_map
    (fun (prefix, files) ->
       List.filter_map
         (fun ((_, path) as f) ->
            if is_page ~min_size f then Some (url_path prefix path) else None)
         files)
    listings
  |> List.sort_uniq String.compare

(* the unreserved and reserved characters of RFC 3986, and [%] *)
let is_uri_char = function
  | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' -> true
  | ':' | '/' | '?' | '#' | '[' | ']' | '@' -> true
  | '!' | '$' | '&' | '\'' | '(' | ')' | '*' | '+' | ',' | ';' | '=' | '%' ->
      true
  | _ -> false

let check_base b =
  match
    List.find_opt
      (fun scheme -> String.starts_with ~prefix:scheme b)
      ["http://"; "https://"]
  with
  | None -> Error "expected an http:// or https:// URL"
  | Some scheme ->
      let rest =
        drop_trailing_slashes
          (String.sub b (String.length scheme)
             (String.length b - String.length scheme))
      in
      if rest = "" || String.starts_with ~prefix:"/" rest
      then Error "expected a host after the scheme"
      else if not (String.for_all is_uri_char rest)
      then Error "expected only the characters of a URL (RFC 3986)"
      else if String.exists (fun c -> c = '?' || c = '#') rest
      then Error "expected no query or fragment"
      else Ok (scheme ^ rest)

let max_urls = 50_000
let max_url_length = 2048

let percent_encode s =
  let b = Buffer.create (String.length s) in
  String.iter
    (fun c ->
       match c with
       | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '-' | '.' | '_' | '~' | '/' ->
           Buffer.add_char b c
       | c -> Printf.bprintf b "%%%02X" (Char.code c))
    s;
  Buffer.contents b

let url ~base path = drop_trailing_slashes base ^ "/" ^ percent_encode path

let render ~base paths =
  let b = Buffer.create 4096 in
  Buffer.add_string b
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n";
  List.iter
    (fun p ->
       Printf.bprintf b "  <url><loc>%s</loc></url>\n"
         (Resolve.html_escape (url ~base p)))
    paths;
  Buffer.add_string b "</urlset>\n";
  Buffer.contents b
