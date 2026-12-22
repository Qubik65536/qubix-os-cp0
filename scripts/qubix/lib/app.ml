(* An app: its name, its folder and its app.conf. *)

(* Lowercase letters, digits and hyphens, starting with a letter, as on Home and in package names. *)
let valid_name name =
  let length = String.length name in
  length > 0 && length <= 32
  && (match name.[0] with 'a' .. 'z' -> true | _ -> false)
  && name.[length - 1] <> '-'
  && String.for_all (function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false) name

let bad_name name = Printf.sprintf "%S isn't a valid name. Use up to 32 lowercase letters, digits and hyphens, starting with a letter." name

(* Zig and dune names can't contain hyphens. *)
let identifier name = String.map (function '-' -> '_' | c -> c) name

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

let read_conf folder =
  let path = Filename.concat folder "app.conf" in
  if Sys.file_exists path then parse_conf (Files.read path)
  else if Sys.file_exists folder then Error (folder ^ " has no app.conf.")
  else Error ("There is no app in " ^ folder ^ ".")

(* A bare name means apps/<name> in the repository; anything with a slash is a path. *)
let folder ~root ~cwd argument =
  if String.contains argument '/' then
    if Filename.is_relative argument then Filename.concat cwd argument else argument
  else Filename.concat (Filename.concat root "apps") argument
