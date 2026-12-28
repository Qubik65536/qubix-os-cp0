(* ./qubix check: looks through an app before it goes on Qubix's own shelf in the Store, and packs it as the
   Store reads it. *)

let ( let* ) = Result.bind

(* What the Store takes at most: apps/store/src/catalogue.zig and version.zig. *)
let max_title = 32
let max_summary = 160
let max_version = 24
let max_package = 16 * 1024 * 1024
let icon_size = 24

type finding =
  | Good of string
  (* The app can't go on the shelf like this. *)
  | Correct of string
  (* A person has to look: a program can't tell whether it is meant to be there. *)
  | Look of string

let line = function Good text -> "OK       " ^ text | Correct text -> "Correct  " ^ text | Look text -> "Look     " ^ text
let is_correct = function Correct _ -> true | _ -> false

let is_digit character = character >= '0' && character <= '9'

(* Digits, letters, dots, hyphens and plus signs, starting with a digit, as the Store wants it. *)
let is_version text =
  text <> "" && String.length text <= max_version && is_digit text.[0]
  && String.for_all (function '0' .. '9' | 'a' .. 'z' | 'A' .. 'Z' | '.' | '-' | '+' -> true | _ -> false) text

(* Words that are written in their own way: special in kit/app_title.zig, which makes the title on the device. A test compares them. *)
let special_words = [ "GPS"; "NFC"; "SSH"; "USB"; "OCaml"; "LoRa" ]

(* field-notes is Field Notes and gps-notes is GPS Notes, unless app.conf has a title. *)
let title_of name =
  let word text =
    let is_it special = String.lowercase_ascii special = String.lowercase_ascii text in
    Option.value (List.find_opt is_it special_words) ~default:(String.capitalize_ascii text)
  in
  String.split_on_char '-' name |> List.map word |> String.concat " "

(* A share code to begin with: the first letters of the name. Whoever keeps the shelf may choose another. *)
let code_of name =
  let plain = String.concat "" (String.split_on_char '-' name) |> String.uppercase_ascii in
  String.sub plain 0 (min 8 (String.length plain))

(* UTF-8 without control characters, such as a tab: isPlainText in apps/store/src/catalogue.zig. The Store leaves out an app with any
   other title or summary. *)
let is_plain text =
  let is_control character = let code = Uchar.to_int character in code < 0x20 || (code >= 0x7f && code < 0xa0) in
  let rec from at =
    at >= String.length text
    ||
    let found = String.get_utf_8_uchar text at in
    Uchar.utf_decode_is_valid found && (not (is_control (Uchar.utf_decode_uchar found))) && from (at + Uchar.utf_decode_length found)
  in
  from 0

(* The lines of app.conf that the shelf needs and that a new app doesn't have yet. *)
let conf_findings ~name text =
  let value key = Option.value (App.value text key) ~default:"" in
  let missing =
    List.filter_map
      (fun (key, example) -> if value key = "" then Some (Printf.sprintf "%s = %s" key example) else None)
      [ ("version", "1.0.0"); ("summary", "What the app does, in a sentence."); ("author", "Ada"); ("licence", "Apache-2.0") ]
  in
  let title = if value "title" = "" then title_of name else value "title" in
  let long label text most = if String.length text > most then [ Correct (Printf.sprintf "The %s in app.conf has %d bytes. The Store shows %d at most." label (String.length text) most) ] else [] in
  let strange label text =
    if is_plain text then [] else [ Correct (Printf.sprintf "The %s in app.conf has a tab, another control character, or bytes that aren't UTF-8. Write plain text on one line." label) ]
  in
  let problems =
    (if missing = [] then [] else [ Correct ("app.conf needs the lines " ^ String.concat " | " missing ^ ", with your own text.") ])
    @ (if value "version" = "" || is_version (value "version") then []
       else [ Correct (Printf.sprintf "The version %S in app.conf isn't valid. Write one such as 1.0.0." (value "version")) ])
    @ long "title" title max_title
    @ strange "title" title
    @ long "summary" (value "summary") max_summary
    @ strange "summary" (value "summary")
  in
  if problems = [] then [ Good "app.conf has a version, summary, author and licence." ] else problems

(* The rows of an icon, or None when it isn't 24 lines of 24 dots and hashes. The package has the file as it is, so nothing is trimmed:
   for kit/icon.zig a space more makes another icon. Lines may end with a carriage return and a newline, and empty ones don't count. *)
let icon_rows text =
  let rows = String.map (function '\r' -> '\n' | mark -> mark) text |> String.split_on_char '\n' |> List.filter (( <> ) "") in
  let is_row row = String.length row = icon_size && String.for_all (fun mark -> mark = '.' || mark = '#') row in
  if List.length rows = icon_size && List.for_all is_row rows then Some rows else None

let icon_findings ~example text =
  match text with
  | None -> [ Correct "There is no icon. Draw one in icon.txt: 24 lines of 24 marks, . and #." ]
  | Some text when icon_rows text = None -> [ Correct "The icon isn't 24 lines of 24 marks, . and #. A space counts as a mark too." ]
  | Some text when icon_rows text = Option.bind example icon_rows -> [ Correct "The icon is still the one of the example. Draw your own in icon.txt." ]
  | Some _ -> [ Good "The icon is 24 by 24." ]

let readme_findings = function
  | None -> [ Correct "There is no README.md. Say what the app does, its keys and what it needs." ]
  | Some text when Compare.contains text "This is the example that a new app starts with" ->
      [ Correct "README.md still describes the example. Say what your app does, its keys and what it needs." ]
  | Some _ -> [ Good "README.md is your own." ]

(* The words of a line, split where a name, an address or a path can't go on. *)
let words line =
  let is_part = function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '-' | '_' | '@' | '/' | '+' -> true | _ -> false in
  String.map (fun character -> if is_part character then character else ' ') line |> String.split_on_char ' ' |> List.filter (( <> ) "")

let is_private_address word =
  match String.split_on_char '.' word |> List.map (fun part -> if part <> "" && String.length part <= 3 && String.for_all is_digit part then int_of_string part else -1) with
  | [ a; b; c; d ] when List.for_all (fun part -> part >= 0 && part <= 255) [ a; b; c; d ] ->
      a = 10 || (a = 192 && b = 168) || (a = 172 && b >= 16 && b <= 31) || (a = 100 && b >= 64 && b <= 127)
  | _ -> false

let is_mail word =
  match String.split_on_char '@' word with
  | [ name; host ] ->
      let host = String.lowercase_ascii host in
      name <> "" && String.contains host '.' && host.[0] <> '.'
      && not (List.exists (fun example -> host = example || String.ends_with ~suffix:("." ^ example) host) [ "example.org"; "example.com"; "example.net" ])
  | _ -> false

(* The home folder of a person in a path, such as /home/ada. The name of the examples is fine. *)
let home_in word =
  match String.split_on_char '/' word with
  | "" :: ("home" | "Users") :: name :: _ when name <> "" && name <> "ada" -> Some name
  | _ -> None

(* What in a line may be private. *)
let private_in line =
  let of_word word =
    if is_mail word then Some "an e-mail address"
    else if is_private_address word then Some "an address of a private network"
    else if home_in word <> None then Some "somebody's home folder"
    else None
  in
  List.find_map of_word (words line)

(* Every file of the app that a person wrote, without what a build makes and without links, which aren't followed. *)
let files_in folder =
  (* The folder itself may be named through a link. *)
  let folder = Unix.realpath folder in
  let rec list relative =
    let path = if relative = "" then folder else Filename.concat folder relative in
    match Files.kind path with
    | Files.Folder ->
        Sys.readdir path |> Array.to_list |> List.sort compare
        |> List.filter (fun name -> not (List.mem name Files.skipped || name = ".git"))
        |> List.concat_map (fun name -> list (if relative = "" then name else relative ^ "/" ^ name))
    | File -> [ relative ]
    | Link | Other | Nothing -> []
  in
  list ""

let private_findings folder =
  let of_file name =
    let base = Filename.basename name in
    let text = Files.read (Filename.concat folder name) in
    if List.mem base [ ".env"; "id_rsa"; "id_ed25519"; "credentials.json" ] || Compare.contains text ("-----BEGIN " ^ "OPENSSH PRIVATE KEY") || Compare.contains text "PRIVATE KEY-----"
    then [ Correct (name ^ " may hold a key or a password. Take it out of the app, and out of Git too.") ]
    else if String.contains text '\000' then []
    else
      String.split_on_char '\n' text
      |> List.mapi (fun index line -> (index + 1, private_in line))
      |> List.filter_map (fun (number, found) -> Option.map (fun what -> Look (Printf.sprintf "%s:%d has %s. Take it out if it is a real one." name number what)) found)
  in
  match List.concat_map of_file (files_in folder) with [] -> [ Good "No key, address or home folder is in the files." ] | found -> found

(* A file of the app, or None when it is missing, no ordinary file, or can't be read. *)
let own_file folder name = match Files.read (Filename.concat folder name) with text -> Some text | exception Sys_error _ -> None

(* The package takes the text of this file, so another name isn't enough. *)
let licence_file = "LICENSE"

let licence_findings folder =
  let is_similar name =
    List.exists (fun prefix -> String.starts_with ~prefix (String.uppercase_ascii name)) [ "LICENSE"; "LICENCE"; "COPYING" ] && own_file folder name <> None
  in
  if own_file folder licence_file <> None then [ Good "The licence is there." ]
  else
    match List.find_opt is_similar (List.sort compare (Array.to_list (Sys.readdir folder))) with
    | Some name -> [ Correct (Printf.sprintf "The licence is in %s. Name the file LICENSE, as the package takes the text from there." name) ]
    | None -> [ Correct "There is no LICENSE file that can be read. Without one nobody may share or change the app." ]

let name_findings ~built_in name =
  if List.mem name built_in then [ Correct ("app.conf: " ^ App.taken_name name) ] else []

(* Everything that can be seen without building. [example] is the icon a new app starts with. *)
let look_through ~built_in ~example folder (conf : App.conf) =
  let read = own_file folder in
  name_findings ~built_in conf.name
  @ conf_findings ~name:conf.name (Option.value (read "app.conf") ~default:"")
  @ icon_findings ~example (read conf.icon)
  @ readme_findings (read "README.md")
  @ licence_findings folder @ private_findings folder

(* A program for the device is an ELF file for arm64. *)
let is_device_program program =
  String.length program > 20 && String.sub program 0 5 = "\x7fELF\x02" && String.get_uint16_le program 18 = 183

(* 24 rows of 6 hexadecimal digits, where bit 23 is the left pixel. *)
let icon_words rows =
  let word row = String.fold_left (fun bits mark -> (bits * 2) + if mark = '#' then 1 else 0) 0 row in
  String.concat " " (List.map (fun row -> Printf.sprintf "%06x" (word row)) rows)

(* The app's block in the index of the Store. *)
let block ~name ~conf ~icon ~package ~archive =
  let value key = Option.value (App.value conf key) ~default:"" in
  let title = if value "title" = "" then title_of name else value "title" in
  String.concat "\n"
    ([
       "app " ^ name;
       "title = " ^ title;
       "version = " ^ value "version";
       "summary = " ^ value "summary";
       Printf.sprintf "size = %d" (String.length archive);
       "code = " ^ code_of name;
       "package = " ^ package;
       "sha256 = " ^ Archive.sha256 archive;
     ]
    @ (match icon_rows icon with Some rows -> [ "icon = " ^ icon_words rows ] | None -> [])
    @ [ "" ])

(* What goes into a package besides the app: its own licence, and those of the kit and of what its language brings along. *)
let licences ~root ~language ~name own =
  let read path = Files.read (Filename.concat root path) in
  Licences.titled name own ^ "\n\n" ^ Licences.text ~read [ "kit"; language ]

(* Writes a store with this one app into [into]: an index and the package. *)
let pack ~into ~name ~conf ~icon ~program ~licences =
  let archive =
    Archive.tar
      [ File ("app.conf", conf, 0o644); File ("icon.txt", icon, 0o644); File ("app", program, 0o755); File ("LICENSES.txt", licences, 0o644) ]
  in
  let version = Option.value (App.value conf "version") ~default:"" in
  let package = Printf.sprintf "packages/%s-%s.tar" name version in
  let* _ = App.check_size conf in
  if String.length archive > max_package then
    Error (Printf.sprintf "The package has %d MB, and the Store takes 16 at most." (String.length archive / 1024 / 1024))
  else begin
    if Sys.file_exists into then Files.remove into;
    Files.make_folder (Filename.concat into "packages");
    Files.write (Filename.concat into package) archive;
    Files.write (Filename.concat into "index") ("qubix-store 1\n\n" ^ block ~name ~conf ~icon ~package ~archive);
    Ok (String.length archive)
  end

let by_hand =
  {|Look at these yourself, since no program can:
  Every key has a hint or shows on Fn+H, and Esc goes back from every screen.
  It reads well in both themes. Its colours come from the theme.
  Long names, an empty list and missing hardware show something sensible.
  It asks before it deletes or sends anything.
  LICENSE names the code, fonts and pictures of others that you added. The package has the licences of the kit already.
  It ran on the device, with ./qubix install --device|}

let check ~root ~cwd argument =
  let* ((folder, conf, language) as app) = Commands.open_app ~root ~cwd argument in
  let example =
    let path = List.fold_left Filename.concat root [ "templates"; "starter"; conf.App.language; "icon.txt" ] in
    if Sys.file_exists path then Some (Files.read path) else None
  in
  let show findings = List.iter (fun finding -> print_endline (line finding)) findings in
  let findings = look_through ~built_in:(App.names_of_system ~root) ~example folder conf in
  show findings;
  flush stdout;
  let count = List.length (List.filter is_correct findings) in
  let things = if count = 1 then "is 1 thing" else Printf.sprintf "are %d things" count in
  if count > 0 then Error (Printf.sprintf "\nIt isn't ready. There %s to correct. The tests and the build come after that." things)
  else
    let* () = Commands.run_in folder language.Commands.test in
    show [ Good "The tests pass." ];
    flush stdout;
    let* _ = Device.for_the_device app in
    let* files = Device.build_app app in
    let program = Files.read (fst (List.hd files)) in
    let* () = if is_device_program program then Ok () else Error "The build for the device isn't a program for arm64 Linux." in
    let read name = Files.read (Filename.concat folder name) in
    let into = List.fold_left Filename.concat folder [ "zig-out"; "store" ] in
    let* size = pack ~into ~name:conf.name ~conf:(read "app.conf") ~icon:(read conf.icon) ~program ~licences:(licences ~root ~language:conf.language ~name:conf.name (read licence_file)) in
    show [ Good (Printf.sprintf "It is built for the device, as a package of %d KB." ((size + 1023) / 1024)) ];
    Ok (Printf.sprintf "\n%s %s.\n\nThe package for the Store is in %s." by_hand argument into)
