# Module `Wodoc.Util`

Small helpers shared by wodoc's modules.

```ocaml
val read_file : string -> string
```
`read_file f` is the contents of the file `f`, which can also be a pipe such as `/dev/stdin`.

```ocaml
val write_file : string -> string -> unit
```
`write_file f s` writes `s` to the file `f`, replacing its contents.

```ocaml
val is_url : string -> bool
```
`is_url p` is `true` if `p` is an `http://` or `https://` URL.

```ocaml
val mkdir_p : string -> unit
```
`mkdir_p dir` creates `dir` and its missing parents, like `mkdir -p`.

```ocaml
val files : string -> string list
```
`files dir` is the regular files below the directory `dir`, at any depth, as paths relative to `dir`, sorted within each directory. Symbolic links are followed, each directory once; an entry that cannot be read (a dangling link) is skipped with a warning on `stderr`. `files dir` is empty when `dir` is not a directory.

```ocaml
val is_version_segment : string -> bool
```
`is_version_segment v` is `true` if `v` can name a version directory in a URL or a path: a non-empty string of ASCII letters, digits, `.`, `_` and `-` that does not start with `.` (so neither `.` nor `..`).
