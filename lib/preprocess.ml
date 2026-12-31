let mopen = "{%wodoc:"
let mclose = "%}"

let find s sub from =
  let len = String.length s and sl = String.length sub in
  let rec go j =
    if j + sl > len
    then None
    else if String.sub s j sl = sub
    then Some j
    else go (j + 1)
  in
  go from

let kind_of_tag = function
  | "val" | "value" -> Some "val"
  | "type" -> Some "type"
  | "exception" -> Some "exception"
  | _ -> None

(* [type:M.t] split into its old-style prefix [type] and [M.t] *)
let old_style_prefix target =
  match String.index_opt target ':' with
  | Some i
    when i > 0
         && String.for_all
              (fun c -> c >= 'a' && c <= 'z')
              (String.sub target 0 i) ->
      ( Some (String.sub target 0 i)
      , String.sub target (i + 1) (String.length target - i - 1) )
  | _ -> None, target

(* The anchor kind of a reference target: odoc anchors these members as
   [#type-t], [#val-x], [#exception-E]. The kind is the tag of the last
   component ([M.type-t], [type-t]), or the old-style prefix of the whole
   target ([type:M.t]). [None] for an untagged target, or a tag that names no
   such member (a module, a page, a section). *)
let anchor_kind target =
  match old_style_prefix target with
  | Some prefix, _ -> kind_of_tag prefix
  | None, _ -> (
      (* the dots of an operator name ([val-(+.)]) do not separate components *)
      let stop =
        match String.index_opt target '(' with
        | Some p -> p
        | None -> String.length target
      in
      let last =
        match String.rindex_from_opt target (stop - 1) '.' with
        | Some i -> String.sub target (i + 1) (String.length target - i - 1)
        | None -> target
      in
      match String.index_opt last '-' with
      | None -> None
      | Some i -> kind_of_tag (String.sub last 0 i))

(* The library a reference target names ([eliom.client] in
   [/eliom.client/Eliom.Client]), or [None]. Such a path leads to a module, where
   [/eliom/page-intro] and [/eliom/Guides/page-intro] lead to manual pages. *)
let library target =
  match String.split_on_char '/' (snd (old_style_prefix target)) with
  | "" :: lib :: (head :: _ as path)
    when head <> ""
         && ((head.[0] >= 'A' && head.[0] <= 'Z')
            || String.starts_with ~prefix:"module-" head)
         && (not (List.exists (String.starts_with ~prefix:"page-") path))
         && Resolve.is_ref_mark ("/" ^ lib) ->
      Some lib
  | _ -> None

(* What {!Resolve} needs to know of a reference and cannot read in odoc's HTML:
   the kind of its target, the library it names, and, for one with no label,
   that it is a reference at all. [None] when odoc's HTML is enough. *)
let ref_marker ~label target =
  if String.starts_with ~prefix:"modules:" target
  then None (* a list of modules *)
  else
    match anchor_kind target, library target with
    | None, None when label -> None
    | kind, lib ->
        let word = function Some w -> " " ^ w | None -> "" in
        Some
          (Printf.sprintf "{%%html:<!--wodoc:ref%s%s-->%%}" (word kind)
             (word (Option.map (fun l -> "/" ^ l) lib)))

let is_space = function ' ' | '\t' | '\n' | '\r' -> true | _ -> false

(* Where odoc reads plain text and would show a marker: the alternative text of a
   media element, and the rest of the line after these tags. *)
let media =
  List.concat_map
    (fun m -> ["{{" ^ m ^ "!"; "{{" ^ m ^ ":"])
    ["image"; "audio"; "video"]

let text_tags = ["@author"; "@since"; "@version"; "@canonical"]

let mark_refs s =
  let len = String.length s in
  let out = Buffer.create (len + 64) in
  let starts_with p i =
    i + String.length p <= len && String.sub s i (String.length p) = p
  in
  (* [p] at [i], followed by white space: odoc's [{v], [{m] and [{math] *)
  let opens p i =
    let e = i + String.length p in
    starts_with p i && e < len && is_space s.[e]
  in
  (* a backslash escapes only these characters *)
  let escape i =
    s.[i] = '\\' && i + 1 < len && String.contains "{}[]@" s.[i + 1]
  in
  (* the index just past the first [close] at or after [i], or [len] *)
  let past close i =
    match find s close i with Some j -> j + String.length close | None -> len
  in
  (* the index just past the [close] matching an [opening] before [i]: inline
     code brackets and math braces nest *)
  let rec past_nested opening close depth i =
    if i >= len
    then len
    else if escape i
    then past_nested opening close depth (i + 2)
    else if s.[i] = opening
    then past_nested opening close (depth + 1) (i + 1)
    else if s.[i] = close
    then
      if depth = 0 then i + 1 else past_nested opening close (depth - 1) (i + 1)
    else past_nested opening close depth (i + 1)
  in
  (* a marker that a previous run already put there is not doubled: the build
     preprocesses installed pages in place, on every run *)
  let add_marker m =
    let bl = Buffer.length out and ml = String.length m in
    if not (bl >= ml && Buffer.sub out (bl - ml) ml = m)
    then Buffer.add_string out m
  in
  let rec go i =
    if i < len
    then
      let copy_to j =
        let j = min j len in
        Buffer.add_substring out s i (j - i);
        go j
      in
      if escape i
      then copy_to (i + 2)
      else if starts_with "{[" i || starts_with "{@" i
      then copy_to (past "]}" (i + 2))
      else if opens "{v" i
      then copy_to (past "v}" (i + 2))
      else if opens "{m" i || opens "{math" i
      then copy_to (past_nested '{' '}' 0 (i + 2))
      else if starts_with "{%" i
      then copy_to (past "%}" (i + 2))
      else if List.exists (fun m -> starts_with m i) media
      then copy_to (past_nested '{' '}' 0 (i + 1))
      else if
        (i = 0 || is_space s.[i - 1])
        && List.exists (fun t -> opens t i) text_tags
      then copy_to (past "\n" i)
      else if starts_with "{!" i || starts_with "{{!" i
      then (
        let label = s.[i + 1] = '{' in
        let target = if label then i + 3 else i + 2 in
        (match String.index_from_opt s target '}' with
        | Some e ->
            Option.iter add_marker
              (ref_marker ~label (String.sub s target (e - target)))
        | None -> ());
        copy_to target)
      else if s.[i] = '['
      then copy_to (past_nested '[' ']' 0 (i + 1))
      else copy_to (i + 1)
  in
  go 0; Buffer.contents out

let directives s =
  let out = Buffer.create (String.length s) in
  let len = String.length s in
  let i = ref 0 in
  while !i < len do
    match find s mopen !i with
    | None ->
        Buffer.add_substring out s !i (len - !i);
        i := len
    | Some start -> (
        Buffer.add_substring out s !i (start - !i);
        let cstart = start + String.length mopen in
        match find s mclose cstart with
        | None ->
            Buffer.add_substring out s start (len - start);
            i := len
        | Some cend ->
            let directive = String.sub s cstart (cend - cstart) in
            Buffer.add_string out "{%html:<!--wodoc:";
            Buffer.add_string out directive;
            Buffer.add_string out "-->%}";
            i := cend + String.length mclose)
  done;
  Buffer.contents out

let string s = directives (mark_refs s)

let tree root =
  List.iter
    (fun rel ->
       if Filename.check_suffix rel ".mld"
       then
         let f = Filename.concat root rel in
         let s = Util.read_file f in
         let out = string s in
         if out <> s then Util.write_file f out)
    (Util.files root)
