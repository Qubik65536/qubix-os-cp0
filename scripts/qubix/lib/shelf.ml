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

let line = function Good text -> "ok       " ^ text | Correct text -> "correct  " ^ text | Look text -> "look     " ^ text
let is_correct = function Correct _ -> true | _ -> false

let is_digit character = character >= '0' && character <= '9'

(* SHA-256, which OCaml's own library doesn't have. *)
let sha256 text =
  let mask = 0xffffffff in
  let constants =
    [|
      0x428a2f98; 0x71374491; 0xb5c0fbcf; 0xe9b5dba5; 0x3956c25b; 0x59f111f1; 0x923f82a4; 0xab1c5ed5;
      0xd807aa98; 0x12835b01; 0x243185be; 0x550c7dc3; 0x72be5d74; 0x80deb1fe; 0x9bdc06a7; 0xc19bf174;
      0xe49b69c1; 0xefbe4786; 0x0fc19dc6; 0x240ca1cc; 0x2de92c6f; 0x4a7484aa; 0x5cb0a9dc; 0x76f988da;
      0x983e5152; 0xa831c66d; 0xb00327c8; 0xbf597fc7; 0xc6e00bf3; 0xd5a79147; 0x06ca6351; 0x14292967;
      0x27b70a85; 0x2e1b2138; 0x4d2c6dfc; 0x53380d13; 0x650a7354; 0x766a0abb; 0x81c2c92e; 0x92722c85;
      0xa2bfe8a1; 0xa81a664b; 0xc24b8b70; 0xc76c51a3; 0xd192e819; 0xd6990624; 0xf40e3585; 0x106aa070;
      0x19a4c116; 0x1e376c08; 0x2748774c; 0x34b0bcb5; 0x391c0cb3; 0x4ed8aa4a; 0x5b9cca4f; 0x682e6ff3;
      0x748f82ee; 0x78a5636f; 0x84c87814; 0x8cc70208; 0x90befffa; 0xa4506ceb; 0xbef9a3f7; 0xc67178f2;
    |]
  in
  let state = [| 0x6a09e667; 0xbb67ae85; 0x3c6ef372; 0xa54ff53a; 0x510e527f; 0x9b05688c; 0x1f83d9ab; 0x5be0cd19 |] in
  let length = String.length text in
  let padded = Bytes.make ((length + 9 + 63) / 64 * 64) '\000' in
  Bytes.blit_string text 0 padded 0 length;
  Bytes.set padded length '\x80';
  Bytes.set_int64_be padded (Bytes.length padded - 8) (Int64.of_int (length * 8));
  let rotated value by = ((value lsr by) lor (value lsl (32 - by))) land mask in
  for block = 0 to (Bytes.length padded / 64) - 1 do
    let words = Array.make 64 0 in
    for i = 0 to 63 do
      words.(i) <-
        (if i < 16 then Int32.to_int (Bytes.get_int32_be padded ((block * 64) + (i * 4))) land mask
         else
           let a = words.(i - 15) and b = words.(i - 2) in
           let low = rotated a 7 lxor rotated a 18 lxor (a lsr 3) and high = rotated b 17 lxor rotated b 19 lxor (b lsr 10) in
           (words.(i - 16) + low + words.(i - 7) + high) land mask)
    done;
    let now = Array.copy state in
    for i = 0 to 63 do
      let a = now.(0) and e = now.(4) in
      let choice = (e land now.(5)) lxor (lnot e land mask land now.(6)) in
      let first = now.(7) + (rotated e 6 lxor rotated e 11 lxor rotated e 25) + choice + constants.(i) + words.(i) in
      let majority = (a land now.(1)) lxor (a land now.(2)) lxor (now.(1) land now.(2)) in
      let second = (rotated a 2 lxor rotated a 13 lxor rotated a 22) + majority in
      Array.blit now 0 now 1 7;
      now.(4) <- (now.(4) + first) land mask;
      now.(0) <- (first + second) land mask
    done;
    Array.iteri (fun i value -> state.(i) <- (state.(i) + value) land mask) now
  done;
  String.concat "" (Array.to_list (Array.map (Printf.sprintf "%08x") state))

(* Digits, letters, dots, hyphens and plus signs, starting with a digit, as the Store wants it. *)
let is_version text =
  text <> "" && String.length text <= max_version && is_digit text.[0]
  && String.for_all (function '0' .. '9' | 'a' .. 'z' | 'A' .. 'Z' | '.' | '-' | '+' -> true | _ -> false) text

(* field-notes is Field Notes, unless app.conf has a title. *)
let title_of name = String.split_on_char '-' name |> List.map String.capitalize_ascii |> String.concat " "

(* A share code to begin with: the first letters of the name. Whoever keeps the shelf may choose another. *)
let code_of name =
  let plain = String.concat "" (String.split_on_char '-' name) |> String.uppercase_ascii in
  String.sub plain 0 (min 8 (String.length plain))

(* The lines of app.conf that the shelf needs and that a new app doesn't have yet. *)
let conf_findings ~name text =
  let value key = Option.value (App.value text key) ~default:"" in
  let missing =
    List.filter_map
      (fun (key, example) -> if value key = "" then Some (Printf.sprintf "%s = %s" key example) else None)
      [ ("version", "1.0.0"); ("summary", "What the app does, in a sentence."); ("author", "Ada"); ("licence", "Apache-2.0") ]
  in
  let title = if value "title" = "" then title_of name else value "title" in
  let long label text most = if String.length text > most then [ Correct (Printf.sprintf "app.conf: the %s has %d bytes. The Store shows %d at most." label (String.length text) most) ] else [] in
  let problems =
    (if missing = [] then [] else [ Correct ("app.conf needs these lines, with your own text: " ^ String.concat " | " missing) ])
    @ (if value "version" = "" || is_version (value "version") then []
       else [ Correct (Printf.sprintf "app.conf: %S is not a version. Write one such as 1.0.0." (value "version")) ])
    @ long "title" title max_title
    @ long "summary" (value "summary") max_summary
  in
  if problems = [] then [ Good "app.conf has a version, summary, author and licence" ] else problems

(* The rows of an icon, or None when it isn't 24 lines of 24 dots and hashes. *)
let icon_rows text =
  let rows = String.split_on_char '\n' text |> List.map String.trim |> List.filter (( <> ) "") in
  let is_row row = String.length row = icon_size && String.for_all (fun mark -> mark = '.' || mark = '#') row in
  if List.length rows = icon_size && List.for_all is_row rows then Some rows else None

let icon_findings ~example text =
  match text with
  | None -> [ Correct "there is no icon. Draw one in icon.txt: 24 lines of 24 marks, . and #." ]
  | Some text when icon_rows text = None -> [ Correct "the icon isn't 24 lines of 24 marks, . and #." ]
  | Some text when Some text = example -> [ Correct "the icon is still the one of the example. Draw your own in icon.txt." ]
  | Some _ -> [ Good "the icon is 24 by 24" ]

let readme_findings = function
  | None -> [ Correct "there is no README.md. Say what the app does, its keys and what it needs." ]
  | Some text when Compare.contains text "This is the example that a new app starts with" ->
      [ Correct "README.md still describes the example. Say what your app does, its keys and what it needs." ]
  | Some _ -> [ Good "README.md is your own" ]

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

(* Every file of the app that a person wrote, without what a build makes. *)
let files_in folder =
  let rec list relative =
    let path = if relative = "" then folder else Filename.concat folder relative in
    if Sys.is_directory path then
      Sys.readdir path |> Array.to_list |> List.sort compare
      |> List.filter (fun name -> not (List.mem name Files.skipped || name = ".git"))
      |> List.concat_map (fun name -> list (if relative = "" then name else relative ^ "/" ^ name))
    else [ relative ]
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
  match List.concat_map of_file (files_in folder) with [] -> [ Good "no key, address or home folder is in the files" ] | found -> found

let licence_findings folder =
  let is_licence name = List.exists (fun prefix -> String.starts_with ~prefix (String.uppercase_ascii name)) [ "LICENSE"; "LICENCE"; "COPYING" ] in
  if Array.exists is_licence (Sys.readdir folder) then [ Good "the licence is there" ]
  else [ Correct "there is no LICENSE file. Without one nobody may share or change the app." ]

let name_findings ~built_in name =
  if List.mem name built_in then [ Correct (Printf.sprintf "%s is an app of Qubix OS itself. Choose another name in app.conf." name) ] else []

(* The apps that come with Qubix OS, from the list in build.zig. *)
let built_in_apps ~root =
  let is_list line = String.starts_with ~prefix:"const built_in_apps" line in
  match List.find_opt is_list (String.split_on_char '\n' (Files.read (Filename.concat root "build.zig"))) with
  | Some line -> String.split_on_char '"' line |> List.filteri (fun index _ -> index mod 2 = 1)
  | None -> []

(* Everything that can be seen without building. [example] is the icon a new app starts with. *)
let look_through ~built_in ~example folder (conf : App.conf) =
  let read name =
    let path = Filename.concat folder name in
    if Sys.file_exists path then Some (Files.read path) else None
  in
  name_findings ~built_in conf.name
  @ conf_findings ~name:conf.name (Option.value (read "app.conf") ~default:"")
  @ icon_findings ~example (read conf.icon)
  @ readme_findings (read "README.md")
  @ licence_findings folder @ private_findings folder

(* A program for the device is an ELF file for arm64. *)
let is_device_program program =
  String.length program > 20 && String.sub program 0 5 = "\x7fELF\x02" && String.get_uint16_le program 18 = 183

(* One file of a tar archive (ustar), without an owner or a time, so that the same app gives the same archive. *)
let tar_entry (name, data, mode) =
  let header = Bytes.make 512 '\000' in
  let put at text = Bytes.blit_string text 0 header at (String.length text) in
  let size = String.length data in
  put 0 name;
  put 100 (Printf.sprintf "%07o" mode);
  put 108 "0000000";
  put 116 "0000000";
  put 124 (Printf.sprintf "%011o" size);
  put 136 "00000000000";
  put 148 "        ";
  put 156 "0";
  put 257 "ustar";
  put 263 "00";
  let sum = Bytes.fold_left (fun sum character -> sum + Char.code character) 0 header in
  put 148 (Printf.sprintf "%06o\000 " sum);
  Bytes.to_string header ^ data ^ String.make (-size land 511) '\000'

let tar files = String.concat "" (List.map tar_entry files) ^ String.make 1024 '\000'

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
       "sha256 = " ^ sha256 archive;
     ]
    @ (match icon_rows icon with Some rows -> [ "icon = " ^ icon_words rows ] | None -> [])
    @ [ "" ])

(* Writes a store with this one app into [into]: an index and the package. *)
let pack ~into ~name ~conf ~icon ~program =
  let archive = tar [ ("app.conf", conf, 0o644); ("icon.txt", icon, 0o644); ("app", program, 0o755) ] in
  let version = Option.value (App.value conf "version") ~default:"" in
  let package = Printf.sprintf "packages/%s-%s.tar" name version in
  if String.length archive > max_package then
    Error (Printf.sprintf "the package has %d MB, and the Store takes 16 at most." (String.length archive / 1024 / 1024))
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
  It ran on the device: ./qubix install --device|}

let check ~root ~cwd argument =
  let* ((folder, conf, language) as app) = Commands.open_app ~root ~cwd argument in
  let example =
    let path = List.fold_left Filename.concat root [ "templates"; "starter"; conf.App.language; "icon.txt" ] in
    if Sys.file_exists path then Some (Files.read path) else None
  in
  let show findings = List.iter (fun finding -> print_endline (line finding)) findings in
  let findings = look_through ~built_in:(built_in_apps ~root) ~example folder conf in
  show findings;
  flush stdout;
  let count = List.length (List.filter is_correct findings) in
  if count > 0 then Error (Printf.sprintf "\nNot ready: %d to correct. The tests and the build come after that." count)
  else
    let* () = Commands.run_in folder language.Commands.test in
    show [ Good "the tests pass" ];
    flush stdout;
    let* _ = Device.for_the_device app in
    let* files = Device.build_app app in
    let program = Files.read (fst (List.hd files)) in
    let* () = if is_device_program program then Ok () else Error "The build for the device isn't a program for arm64 Linux." in
    let read name = Files.read (Filename.concat folder name) in
    let into = List.fold_left Filename.concat folder [ "zig-out"; "store" ] in
    let* size = pack ~into ~name:conf.name ~conf:(read "app.conf") ~icon:(read conf.icon) ~program in
    show [ Good (Printf.sprintf "it is built for the device: a package of %d KB" ((size + 1023) / 1024)) ];
    Ok (Printf.sprintf "\n%s %s\n\nPacked for the Store in %s" by_hand argument into)
