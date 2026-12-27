(* What a new app changes in its build files: the name and the kit in build.zig.zon, and the path to
   the kit wherever else a template names it, such as Cargo.toml. *)

(* A text between the quotes of a build file: these formats keep UTF-8 as it is, and write quotes, backslashes and control
   characters with a backslash. OCaml's own %S writes other bytes as decimal numbers, which none but dune can read. *)
let quoted control text =
  let escaped = function
    | ('"' | '\\') as mark -> Printf.sprintf "\\%c" mark
    | ('\000' .. '\031' | '\127') as mark -> control (Char.code mark)
    | other -> String.make 1 other
  in
  String.concat "" (List.map escaped (List.of_seq (String.to_seq text)))

let zig_text = quoted (Printf.sprintf "\\x%02x")
let toml_text = quoted (Printf.sprintf "\\u%04x")

(* In dune %{ starts a variable. *)
let dune_text text =
  let rec go at = function
    | rest when at >= String.length rest -> ""
    | rest when at + 1 < String.length rest && rest.[at] = '%' && rest.[at + 1] = '{' -> "\\%{" ^ go (at + 2) rest
    | rest -> String.make 1 rest.[at] ^ go (at + 1) rest
  in
  go 0 (quoted (Printf.sprintf "\\x%02x") text)

(* CRC-32, as Zig checks the fingerprint of a package against its name. *)
let crc32 text =
  let table =
    Array.init 256 (fun n ->
        let c = ref n in
        for _ = 1 to 8 do
          c := if !c land 1 = 1 then 0xEDB88320 lxor (!c lsr 1) else !c lsr 1
        done;
        !c)
  in
  let c = ref 0xFFFFFFFF in
  String.iter (fun ch -> c := table.((!c lxor Char.code ch) land 0xFF) lxor (!c lsr 8)) text;
  !c lxor 0xFFFFFFFF

(* A random id in the low half and the checksum of the name in the high half. *)
let fingerprint name =
  let id = 1 + Random.full_int 0xFFFFFFFE in
  Printf.sprintf "0x%08x%08x" (crc32 name) id

(* The words of Zig itself. None of them can be the name of a package, not even in quotes. *)
let keywords =
  String.split_on_char ' '
    "addrspace align allowzero and anyframe anytype asm break callconv catch comptime const continue defer else enum errdefer \
     error export extern fn for if inline noalias noinline nosuspend opaque or orelse packed pub resume return \
     linksection struct suspend switch test threadlocal try union unreachable var volatile while"

(* The package name in a build.zig.zon, `.name = .pixel_pet,`. The build names the program after it. *)
let package_name text =
  String.split_on_char '\n' text
  |> List.find_map (fun line ->
         let line = String.trim line in
         let prefix = ".name = ." in
         if String.starts_with ~prefix line then
           let rest = String.sub line (String.length prefix) (String.length line - String.length prefix) in
           Some (String.sub rest 0 (try String.index rest ',' with Not_found -> String.length rest))
         else None)

(* The number of spaces at the start of a line. *)
let leading text =
  let n = ref 0 in
  while !n < String.length text && text.[!n] = ' ' do incr n done;
  !n

(* Rewrites the name, the fingerprint and the path to the kit. Fails if the template changed. *)
let manifest ~name ~kit text =
  let changed = ref [] in
  let line text =
    let trimmed = String.trim text in
    let indent = String.sub text 0 (leading text) in
    let starts prefix = String.starts_with ~prefix trimmed in
    let replace key value =
      changed := key :: !changed;
      indent ^ value
    in
    if starts ".name = ." then replace "name" (Printf.sprintf ".name = .%s," name)
    else if starts ".fingerprint = " then
      replace "fingerprint" (Printf.sprintf ".fingerprint = %s, // made from the name above, as Zig expects" (fingerprint name))
    else if starts ".kit = .{ .path = " then replace "kit" (Printf.sprintf ".kit = .{ .path = \"%s\" }," (zig_text kit))
    else text
  in
  let result = String.split_on_char '\n' text |> List.map line |> String.concat "\n" in
  if List.sort compare !changed = [ "fingerprint"; "kit"; "name" ] then Ok result
  else Error "The template's build.zig.zon has changed. Update scripts/qubix/lib/zig.ml."

(* Where [pattern] is in [text] from [from] on. *)
let rec find_from text pattern from =
  if from + String.length pattern > String.length text then None
  else if String.sub text from (String.length pattern) = pattern then Some from
  else find_from text pattern (from + 1)

(* dune lets few characters into %{…}, no space and nothing beyond ASCII. For another path the rule becomes two, with the
   path outside of the variable: one for zig build, which sets QUBIX_KIT, and one for dune alone. *)
let dune_rules ~pattern ~kit text =
  let start = "(rule\n (copy %{env:QUBIX_KIT=" ^ pattern ^ "}" in
  let rec go from =
    match find_from text start from with
    | None -> String.sub text from (String.length text - from)
    | Some at -> (
        let rest = at + String.length start in
        match (String.index_from_opt text rest ' ', find_from text "))" rest) with
        | Some space, Some stop when space < stop ->
            let source = String.sub text rest (space - rest) and target = String.sub text (space + 1) (stop - space - 1) in
            let rule sign folder =
              Printf.sprintf "(rule\n (enabled_if (%s \"%%{env:QUBIX_KIT=}\" \"\"))\n (action (copy \"%s%s\" %s)))" sign folder source target
            in
            String.sub text from (at - from) ^ rule "=" (dune_text kit) ^ "\n\n" ^ rule "<>" "%{env:QUBIX_KIT=}" ^ go (stop + 2)
        | _ -> String.sub text from (String.length text - from))
  in
  go 0

(* A template names the kit by its path from the template's folder, [template_kit], such as
   ../../kit for templates/zig, followed by a path in the kit, a quote or the end of a dune
   variable. A file in a subfolder, such as qubix/dune, goes up once more for each level. Fails if
   the file names no kit, or if one of its places can't take the path. *)
let kit_paths ~template_kit ~kit ~path text =
  let up = String.concat "" (List.init (List.length (String.split_on_char '/' path) - 1) (fun _ -> "../")) in
  let pattern = up ^ template_kit in
  let is_dune = Filename.basename path = "dune" in
  let is_plain = String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '/' -> true | _ -> false) kit in
  let replacement = if is_dune then up ^ kit else up ^ toml_text kit in
  let ends at = at < String.length text && List.mem text.[at] [ '/'; '"'; '}' ] in
  let rec replace from found =
    match find_from text pattern from with
    | Some at when ends (at + String.length pattern) ->
        String.sub text from (at - from) ^ replacement ^ replace (at + String.length pattern) true
    | Some at -> String.sub text from (at + 1 - from) ^ replace (at + 1) found
    | None -> if found then String.sub text from (String.length text - from) else raise Not_found
  in
  let changed = Error ("The template's " ^ path ^ " no longer names the kit. Update scripts/qubix/lib/zig.ml.") in
  if is_dune && not is_plain then
    let result = dune_rules ~pattern ~kit:(up ^ kit) text in
    if result = text || find_from result ("=" ^ pattern) 0 <> None then changed else Ok result
  else match replace 0 false with result -> Ok result | exception Not_found -> changed
