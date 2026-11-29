(* git quotes a path with unusual bytes (see core.quotePath): in double quotes,
   with C escapes, and the bytes outside ASCII as three-digit octal escapes. *)
let unquote_git s =
  let n = String.length s in
  if n < 2 || s.[0] <> '"' || s.[n - 1] <> '"'
  then Some s
  else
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
    go 1

let parse_size s =
  if s <> "" && String.for_all (fun c -> c >= '0' && c <= '9') s
  then int_of_string_opt s
  else None

let parse_line line =
  match String.index_opt line '\t' with
  | None -> None
  | Some i -> (
      let path = String.sub line (i + 1) (String.length line - i - 1) in
      match parse_size (String.sub line 0 i), unquote_git path with
      | Some size, Some path when path <> "" -> Some (size, path)
      | _ -> None)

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
          | Some e -> go (n + 1) (e :: acc) rest
          | None ->
              Error
                (Printf.sprintf "line %d: expected <size><TAB><path>, got %S" n
                   line))
  in
  go 1 [] (String.split_on_char '\n' s)

let drop_trailing_slashes s =
  let j = ref (String.length s) in
  while !j > 0 && s.[!j - 1] = '/' do
    decr j
  done;
  String.sub s 0 !j

(* [s] without its surrounding slashes, so that it joins with a path *)
let trim_slashes s =
  let s = drop_trailing_slashes s in
  let i = ref 0 in
  while !i < String.length s && s.[!i] = '/' do
    incr i
  done;
  String.sub s !i (String.length s - !i)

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
  match trim_slashes prefix with "" -> path | p -> p ^ "/" ^ path

let pages ~min_size listings =
  List.concat_map
    (fun (prefix, files) ->
       List.filter_map
         (fun ((_, path) as f) ->
            if is_page ~min_size f then Some (url_path prefix path) else None)
         files)
    listings
  |> List.sort_uniq String.compare

let max_urls = 50_000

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

let xml_escape s =
  let b = Buffer.create (String.length s) in
  String.iter
    (function
      | '&' -> Buffer.add_string b "&amp;"
      | '<' -> Buffer.add_string b "&lt;"
      | '>' -> Buffer.add_string b "&gt;"
      | '"' -> Buffer.add_string b "&quot;"
      | '\'' -> Buffer.add_string b "&apos;"
      | c -> Buffer.add_char b c)
    s;
  Buffer.contents b

let render ~base paths =
  let base = xml_escape (drop_trailing_slashes base) in
  let b = Buffer.create 4096 in
  Buffer.add_string b
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n";
  List.iter
    (fun p ->
       Printf.bprintf b "  <url><loc>%s/%s</loc></url>\n" base
         (percent_encode p))
    paths;
  Buffer.add_string b "</urlset>\n";
  Buffer.contents b
