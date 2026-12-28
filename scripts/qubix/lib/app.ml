(* An app: its name, its folder and its app.conf. *)

(* Lowercase letters, digits and hyphens, starting with a letter, as on Home and in package names. *)
let valid_name name =
  let length = String.length name in
  length > 0 && length <= 32
  && (match name.[0] with 'a' .. 'z' -> true | _ -> false)
  && name.[length - 1] <> '-'
  && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) name

let bad_name name =
  Printf.sprintf "%S isn't a valid name. Use up to 32 lowercase letters, digits and hyphens. Start with a letter, and don't end with a hyphen." name

(* The name of the app's package and program. Zig and dune names can't contain hyphens, and a word of Zig such as test
   can't be a package: that one becomes test_app. *)
let identifier name =
  let plain = String.map (function '-' -> '_' | c -> c) name in
  if List.mem plain Zig.keywords then plain ^ "_app" else plain

type conf = { name : string; language : string; icon : string }

(* The value of a key in app.conf: one "key = value" per line. Lines that start with # are comments. *)
let value text key =
  String.split_on_char '\n' text
  |> List.find_map (fun line ->
         let line = String.trim line in
         if line = "" || line.[0] = '#' then None
         else
           match String.index_opt line '=' with
           | Some at when String.trim (String.sub line 0 at) = key ->
               Some (String.trim (String.sub line (at + 1) (String.length line - at - 1)))
           | _ -> None)

let parse_conf text =
  let value = value text in
  match (value "name", value "language") with
  (* The name is a folder's name too, which installing the app replaces. *)
  | Some name, Some _ when not (valid_name name) -> Error ("app.conf: " ^ bad_name name)
  | Some name, Some language -> Ok { name; language; icon = Option.value (value "icon") ~default:"icon.txt" }
  | _ -> Error "app.conf needs a name and a language."

(* Home and the Store read no more of an app.conf. A longer one may lose its name there, or a line such as background. *)
let max_conf = 2048

let check_length length =
  if length <= max_conf then Ok ()
  else Error (Printf.sprintf "app.conf has %d bytes, and Qubix OS reads %d at most. Make it shorter." length max_conf)

let check_size text = Result.map (fun () -> text) (check_length (String.length text))

(* The name in an app.conf, also in one that is too long. Of that one the start counts, without the line that is cut, as half
   a name may be the name of another app. *)
let name_in path =
  let text = Files.read_start ~most:(max_conf + 1) path in
  let whole = if String.length text <= max_conf then String.length text else Option.value (String.rindex_opt text '\n') ~default:0 in
  value (String.sub text 0 whole) "name"

let read_conf folder =
  let path = Filename.concat folder "app.conf" in
  if Sys.file_exists path then
    let found = Unix.stat path in
    if found.st_kind <> Unix.S_REG then Error (path ^ " isn't a regular file.")
    else Result.bind (check_length found.st_size) (fun () -> parse_conf (Files.read path))
  else if Sys.file_exists folder then Error (folder ^ " has no app.conf.")
  else Error ("There is no app in " ^ folder ^ ".")

(* The names of the built-in apps, from the lists of system/apps.zig that Home shows. *)
let built_in_names ~root =
  let path = List.fold_left Filename.concat root [ "system"; "apps.zig" ] in
  let name_in line =
    match (String.starts_with ~prefix:".{ .kind = ." line, String.split_on_char '"' line) with
    | true, before :: name :: _ when String.ends_with ~suffix:".name = " before -> Some name
    | _ -> None
  in
  let lines = if Sys.file_exists path then String.split_on_char '\n' (Files.read path) else [] in
  List.filter_map (fun line -> name_in (String.trim line)) lines

(* The names that Qubix OS uses itself: its apps, and its two other programs. new, check and install ask this one list. *)
let names_of_system ~root = built_in_names ~root @ [ "system"; "pinyin" ]

let taken_name name = Printf.sprintf "Qubix OS uses the name %s itself, so Home wouldn't show the app. Choose another name." name

(* A bare name means apps/<name> in the repository; anything with a slash is a path. *)
let folder ~root ~cwd argument =
  if String.contains argument '/' then
    if Filename.is_relative argument then Filename.concat cwd argument else argument
  else Filename.concat (Filename.concat root "apps") argument
