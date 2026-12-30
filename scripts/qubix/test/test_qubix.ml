(* Tests for the ./qubix command: names, app.conf, paths, Zig manifests and new apps; and that the
   code samples of the guides and the component reference of docs/2-making-apps/10-component-reference.md match the files they come
   from. *)

open Qubix

let check label condition = if not condition then failwith ("failed: " ^ label)

let names () =
  List.iter (fun name -> check name (App.valid_name name)) [ "pixel-pet"; "tree"; "app2" ];
  List.iter (fun name -> check name (not (App.valid_name name))) [ ""; "Pixel"; "2app"; "pet-"; "a b"; "pet_go" ];
  check "identifier" (App.identifier "pixel-pet" = "pixel_pet");
  check "the rule about the last hyphen" (Str_find.contains (App.bad_name "pet-") "don't end with a hyphen")

let conf () =
  (match App.parse_conf "# comment\nname = tree\nlanguage = zig\n" with
  | Ok conf -> check "conf" (conf.name = "tree" && conf.language = "zig" && conf.icon = "icon.txt")
  | Error _ -> failwith "conf");
  (* A line that nothing reads yet, such as the summary, changes nothing, whatever is in it. *)
  (match App.parse_conf "# name = other\nsummary = name = nice, # 1\nauthor = Ada\nlicence = Apache-2.0\nname = tree\nlanguage = zig\n" with
  | Ok conf -> check "conf with more lines" (conf = { App.name = "tree"; language = "zig"; icon = "icon.txt" })
  | Error _ -> failwith "conf with more lines");
  (* Installing replaces the folder of that name, so no name may lead out of the apps folder. *)
  List.iter
    (fun name -> check ("conf name " ^ name) (Result.is_error (App.parse_conf ("name = " ^ name ^ "\nlanguage = zig\n"))))
    [ ""; ".."; "../tree"; "a/b"; "Tree" ]

(* The limit counts the whole file: a last line that crosses it would be cut for Home. *)
let long_conf () =
  let folder = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-conf-%d" (Unix.getpid ())) in
  Files.make_folder folder;
  let read length =
    let start = "name = tree\nlanguage = zig\n" and last = "\nbackground = yes" in
    Files.write (Filename.concat folder "app.conf") (start ^ "#" ^ String.make (length - String.length start - String.length last - 1) 'x' ^ last);
    App.read_conf folder
  in
  check "an app.conf of 2048 bytes" (Result.is_ok (read 2048));
  check "one byte more" (read 2049 = Error "app.conf has 2049 bytes, and Qubix OS reads 2048 at most. Make it shorter.");
  (* The name still counts for a damaged app, but not half of one in the line that is cut. *)
  let conf = Filename.concat folder "app.conf" in
  check "its name" (App.name_in conf = Some "tree");
  let cut = "name = pet" in
  Files.write conf ("#" ^ String.make (App.max_conf - String.length cut - 1) 'x' ^ "\n" ^ cut ^ "-rock\n");
  check "half a name" (App.name_in conf = None);
  if not Sys.win32 then begin
    Sys.remove conf;
    Unix.mkfifo conf 0o644;
    check "a pipe is never waited for" (App.read_conf folder = Error (conf ^ " isn't a regular file."));
    check "nor in a list" (match Files.read conf with _ -> false | exception Sys_error _ -> true)
  end;
  check "none goes into a package"
    (Result.is_error (Shelf.pack ~into:(Filename.concat folder "store") ~name:"tree" ~conf:(String.make 2049 '#') ~icon:"" ~program:"" ~licences:"")
    && not (Sys.file_exists (Filename.concat folder "store")));
  Files.remove folder

let checksum () =
  (* The root package's fingerprint starts with this checksum of its name. *)
  check "crc32" (Zig.crc32 "qubix_os_cp0" = 0x537c01cb);
  check "fingerprint" (String.sub (Zig.fingerprint "qubix_kit") 0 10 = "0x2baaaa62")

let manifest () =
  let template =
    ".{\n    .name = .qubix_catalogue,\n    .fingerprint = 0x1, // x\n    .dependencies = .{\n        .kit = .{ .path = \"../../kit\" },\n    },\n}\n"
  in
  match Zig.manifest ~name:"pixel_pet" ~kit:"../../../kit" template with
  | Ok text ->
      check "name" (String.length text > 0 && Str_find.contains text "    .name = .pixel_pet,");
      check "kit" (Str_find.contains text ".kit = .{ .path = \"../../../kit\" },");
      check "fingerprint" (Str_find.contains text (".fingerprint = 0x" ^ Printf.sprintf "%08x" (Zig.crc32 "pixel_pet")))
  | Error message -> failwith message

let kit_paths () =
  let cargo = "qubix = { path = \"../../kit/bindings/rust\" }\nqubix = { path = \"../../kit/bindings/rust\", features = [] }\n" in
  (match Zig.kit_paths ~template_kit:"../../kit" ~kit:"../../../my kit" ~path:"Cargo.toml" cargo with
  | Ok text ->
      check "cargo" (Str_find.contains text "path = \"../../../my kit/bindings/rust\" }");
      check "both" (not (Str_find.contains text "\"../../kit/"))
  | Error message -> failwith message);
  (match Zig.kit_paths ~template_kit:"../../kit" ~kit:"../k" ~path:"qubix/dune" "(copy %{env:QUBIX_KIT=../../../kit}/bindings/ocaml/qubix.ml qubix.ml)" with
  | Ok text -> check "dune" (text = "(copy %{env:QUBIX_KIT=../../k}/bindings/ocaml/qubix.ml qubix.ml)")
  | Error message -> failwith message);
  (* A starter is a level deeper, in templates/starter/<language>. *)
  (match Zig.kit_paths ~template_kit:"../../../kit" ~kit:"../k" ~path:"test/dune" "(copy %{env:QUBIX_KIT=../../../../kit}/bindings)" with
  | Ok text -> check "starter" (text = "(copy %{env:QUBIX_KIT=../../k}/bindings)")
  | Error message -> failwith message);
  check "only the kit" (Result.is_error (Zig.kit_paths ~template_kit:"../../kit" ~kit:"../k" ~path:"Cargo.toml" "path = \"../../kitchen\""));
  check "no kit" (Result.is_error (Zig.kit_paths ~template_kit:"../../kit" ~kit:"../k" ~path:"Cargo.toml" "[package]\n"));
  (* Each file has its own way to write a quote, a backslash and a control character, and all keep UTF-8. *)
  let odd = "../开发 \"kit\"\\\t%{x}" in
  let written control percent = {|../开发 \"kit\"\\|} ^ control ^ percent ^ "{x}" in
  check "a path for Zig" (Zig.zig_text odd = written {|\x09|} "%");
  check "a path for Cargo" (Zig.toml_text odd = written ({|\|} ^ "u0009") "%");
  check "a path for dune" (Zig.dune_text odd = written {|\x09|} {|\%|});
  let rule = "; Before.\n(rule\n (copy %{env:QUBIX_KIT=../../../kit}/bindings/ocaml/qubix.ml qubix.ml))\n\n(library)\n" in
  check "a rule for a path that a variable can't hold"
    (Zig.kit_paths ~template_kit:"../../kit" ~kit:"../my kit" ~path:"qubix/dune" rule
    = Ok
        {|; Before.
(rule
 (enabled_if (= "%{env:QUBIX_KIT=}" ""))
 (action (copy "../../my kit/bindings/ocaml/qubix.ml" qubix.ml)))

(rule
 (enabled_if (<> "%{env:QUBIX_KIT=}" ""))
 (action (copy "%{env:QUBIX_KIT=}/bindings/ocaml/qubix.ml" qubix.ml)))

(library)
|});
  check "a rule of another form"
    (Result.is_error (Zig.kit_paths ~template_kit:"../../kit" ~kit:"../my kit" ~path:"qubix/dune" "(copy  %{env:QUBIX_KIT=../../../kit}/a a)"))

let package () =
  check "package name" (Zig.package_name ".{\n    .name = .pixel_pet,\n" = Some "pixel_pet");
  check "no name" (Zig.package_name ".{}" = None);
  (* A word of Zig can't be the name of a package, so an app of that name couldn't be built. *)
  check "words of Zig" (List.map App.identifier [ "test"; "error"; "tests"; "test-app" ] = [ "test_app"; "error_app"; "tests"; "test_app" ])

let folders () =
  check "bare name" (App.folder ~root:"/r" ~cwd:"/c" "pet" = "/r/apps/pet");
  check "path" (App.folder ~root:"/r" ~cwd:"/c" "./pet" = "/c/./pet");
  let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-test-%d" (Unix.getpid ())) in
  Files.make_folder (Filename.concat base "a/b");
  Files.make_folder (Filename.concat base "kit");
  check "relative" (Files.relative ~from:(Filename.concat base "a/b") (Filename.concat base "kit") = "../../kit")

(* The repository, found from the folder dune runs the tests in. *)
let repository () =
  let rec up folder =
    if Sys.file_exists (Filename.concat folder "templates/starter") then folder
    else if Filename.dirname folder = folder then failwith "the tests run outside the repository"
    else up (Filename.dirname folder)
  in
  up (Sys.getcwd ())

(* The names in a list of build.zig, such as "const rust_apps". *)
let listed_in_build ~root prefix =
  match List.find_opt (String.starts_with ~prefix) (String.split_on_char '\n' (Files.read (Filename.concat root "build.zig"))) with
  | Some line -> String.split_on_char '"' line |> List.filteri (fun index _ -> index mod 2 = 1)
  | None -> failwith ("build.zig has no " ^ prefix)

(* new, check and install ask one list of the names that Qubix OS uses itself. It has every program of the build. *)
let names_of_system () =
  let root = repository () in
  let names = App.names_of_system ~root in
  let listed = listed_in_build ~root in
  let built = listed "const built_in_apps" @ listed "const languages" @ listed "const rust_apps" @ [ "pinyin"; "system" ] in
  check "the build has a list" (List.length built > 30);
  List.iter (fun name -> check (name ^ " is a name of Qubix OS") (List.mem name names)) built;
  List.iter (fun name -> check (name ^ " is in the build") (List.mem name built)) names;
  (* The Store is an app of its own and can't read system/apps.zig, so it has the names and the number of Home once more. *)
  let read path = Files.read (List.fold_left Filename.concat root path) in
  let store = read [ "apps"; "store"; "src"; "home.zig" ] in
  (* The list is the first thing in braces. *)
  let list = List.hd (String.split_on_char '}' (List.nth (String.split_on_char '{' store) 1)) in
  check "the Store has the same names"
    (List.sort compare (List.filteri (fun index _ -> index mod 2 = 1) (String.split_on_char '"' list)) = List.sort compare names);
  let rec quoted_after start = function
    | before :: text :: _ when String.ends_with ~suffix:start before -> text
    | _ :: rest -> quoted_after start rest
    | [] -> ""
  in
  let list = quoted_after "\ntaken=" (String.split_on_char '"' Device.script) in
  check "the script for the device has them too"
    (List.sort compare (List.filter (fun name -> name <> "" && name <> "\\") (List.concat_map (String.split_on_char ' ') (String.split_on_char '\n' list))) = List.sort compare names);
  let room = string_of_int Installed.room in
  check "the same room on Home" (Str_find.contains (read [ "system"; "apps.zig" ]) ("pub const max_installed = " ^ room ^ ";"));
  check "and in the Store" (Str_find.contains store ("pub const room = " ^ room ^ ";"));
  check "and in the script for the device" (Str_find.contains Device.script ("[ $others -lt " ^ room ^ " ]"));
  let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-names-%d" (Unix.getpid ())) in
  List.iter
    (fun name ->
      check ("no new app with the name " ^ name)
        (Commands.create ~root ~cwd:base ~language:"zig" ~catalogue:false ("./" ^ name) = Error (App.taken_name name)))
    [ "calculator"; "go"; "christmas-tree"; "catalogue" ];
  check "nothing is made" (Files.kind base = Files.Nothing);
  let conf name = { App.name; language = "zig"; icon = "icon.txt" } in
  Files.make_folder (Filename.concat base "go");
  check "another app of that name" (Result.is_error (Commands.check_name ~root (Filename.concat base "go") (conf "go")));
  check "an app of its own name" (Commands.check_name ~root (Filename.concat base "go") (conf "gone") = Ok ());
  check "Calculator itself" (Commands.is_built_in ~root (Filename.concat root "apps/calculator") (conf "calculator"));
  check "the catalogue itself" (Commands.is_built_in ~root (Filename.concat root "templates/zig") (conf "catalogue"));
  (* Every app on Home opens by its name with a push, also one without a folder of that name, and by its folder if it has one. *)
  let opens argument = match Device.app_to_open ~root ~cwd:root argument with Ok (`Built_in name) -> name | Ok (`Own _) -> "one's own" | Error _ -> "none" in
  let names = App.built_in_names ~root in
  check "the list is read" (List.for_all (fun name -> List.mem name names) [ "files"; "go"; "snake"; "catalogue" ]);
  List.iter
    (fun name ->
      check ("push " ^ name) (opens name = name);
      let folder = "apps/" ^ name in
      if Sys.file_exists (Filename.concat root folder) then check ("push " ^ folder) (opens folder = name))
    names;
  List.iter (fun name -> check ("no app " ^ name) (opens name = "none")) [ "system"; "pinyin" ];
  Files.remove base

(* compare may start with a catalogue in any language, so the names of its demos are read from each. *)
let demos () =
  let root = repository () in
  let names language = List.sort compare (Compare.demo_names (Filename.concat root ("templates/" ^ language))) in
  let zig = names "zig" in
  check "72 demos" (List.length zig = 72 && List.mem "Slider" zig && List.mem "Key Hints" zig);
  List.iter (fun language -> check ("the demos in " ^ language) (names language = zig)) [ "cpp"; "rust"; "ocaml" ];
  let compare apps only = Commands.compare ~root ~cwd:root ~only ~fuzz:0 apps in
  let is label expected result = check label (match result with Error text -> Str_find.contains text expected | Ok _ -> false) in
  is "an unknown demo" "templates/rust has no demo with the name Slidder." (compare [ "templates/rust"; "templates/cpp" ] [ "Slider"; "Slidder" ]);
  is "two kinds" "apps of one kind" (compare [ "templates/rust"; "templates/starter/cpp" ] []);
  is "a starter has no demos" "a starter has none" (compare [ "templates/starter/rust"; "templates/starter/cpp" ] [ "Slider" ]);
  is "one app" "two apps or more" (compare [ "templates/rust" ] [])

(* Each wrong argument gets one sentence and exit status 1. *)
let command_line () =
  let said = Filename.temp_file "qubix" ".txt" in
  let is expected arguments =
    let label = "./qubix " ^ String.concat " " arguments in
    let status = Sys.command (Filename.quote_command "../bin/main.exe" ~stdout:said ~stderr:said arguments) in
    let text = Files.read said in
    check (Printf.sprintf "%s: %S" label text) (text = expected ^ "\n" && status = 1)
  in
  let fuzz = "--fuzz needs a whole number from 1 to 10000, such as --fuzz 100." in
  is fuzz [ "compare"; "--fuzz"; "typo"; "a"; "b" ];
  is fuzz [ "compare"; "a"; "b"; "--fuzz"; "0" ];
  is fuzz [ "compare"; "a"; "b"; "--fuzz"; "-3" ];
  is fuzz [ "compare"; "a"; "b"; "--fuzz"; "99999999999999999999" ];
  is "--fuzz needs a value after it." [ "compare"; "a"; "b"; "--fuzz" ];
  is "--only needs a value after it." [ "compare"; "a"; "b"; "--only"; "--fuzz"; "3" ];
  is "--only needs the names of demos, such as --only Slider,Tabs." [ "compare"; "a"; "b"; "--only"; "Slider,," ];
  is "--fuzz presses random keys in the whole catalogue, so it doesn't go with --only." [ "compare"; "a"; "b"; "--only"; "Tabs"; "--fuzz"; "3" ];
  is "./qubix compare needs two apps or more." [ "compare" ];
  is "./qubix install has no option --devcie." [ "install"; "--devcie"; "pet" ];
  is "./qubix install needs one app, such as ./qubix install my-app." [ "install" ];
  is "./qubix new needs a language and a name, such as ./qubix new zig my-app." [ "new"; "zig" ];
  is "./qubix uninstall needs the name of one app, such as ./qubix uninstall my-app." [ "uninstall"; "a"; "b" ];
  is "./qubix run needs one app, such as ./qubix run my-app." [ "run" ];
  is "./qubix apps takes only --device." [ "apps"; "pet" ];
  is "./qubix package takes only --install." [ "package"; "now" ];
  is "./qubix push takes one app at most, such as ./qubix push my-app." [ "push"; "a"; "b" ];
  is "./qubix stop takes nothing after it." [ "stop"; "now" ];
  is "./qubix screenshot takes one file at most, such as ./qubix screenshot home.png." [ "screenshot"; "a"; "b" ];
  is "./qubix mirror takes only options, such as ./qubix mirror --record home.mp4." [ "mirror"; "home.mp4" ];
  is "./qubix mirror has no option --size." [ "mirror"; "--size"; "4" ];
  is "--record needs a value after it." [ "mirror"; "--record"; "--scale"; "2" ];
  is "--scale needs a whole number from 1 to 8, such as --scale 4." [ "mirror"; "--scale"; "9" ];
  is "--fps needs a whole number from 1 to 60, such as --fps 15." [ "mirror"; "--fps"; "0" ];
  is "./qubix key needs keys, such as h i enter." [ "key" ];
  is "There is no command instal. ./qubix help lists the commands." [ "instal"; "pet" ];
  is (App.bad_name "timer-") [ "new"; "zig"; "timer-" ];
  check "help" (Sys.command (Filename.quote_command "../bin/main.exe" ~stdout:said [ "new"; "--help" ]) = 0);
  check "a key that is a hyphen" ((Arguments.parse ~command:"key" ~flags:[ "--any" ] [ "-"; "--any" ] |> Result.get_ok).rest = [ "-" ]);
  Sys.remove said

(* Where the links of a line go, such as ../kit/ui/keys.zig. *)
let link_targets line =
  let rec go from found =
    match Str_find.index_from line from "](" with
    | None -> List.rev found
    | Some start -> (
        match String.index_from_opt line (start + 2) ')' with
        | None -> List.rev found
        | Some stop -> go (stop + 1) (String.sub line (start + 2) (stop - start - 2) :: found))
  in
  go 0 []

(* The files of a starter besides its screen, which no catalogue has. *)
let starter_files = function
  | "cpp" -> [ "src/main.cpp"; "src/screens/counter.hpp"; "src/model/count.hpp"; "test/count.cpp"; "test/counter.cpp" ]
  | "rust" -> [ "src/lib.rs"; "src/screens/mod.rs"; "src/model/mod.rs"; "src/model/count.rs" ]
  | "ocaml" -> [ "src/app.ml"; "src/screens/dune"; "src/model/dune"; "src/model/count.ml"; "test/test_count.ml"; "test/test_counter.ml" ]
  | _ -> [ "src/main.zig"; "src/model/count.zig" ]

(* What ./qubix new writes into the guides of an app: its name, where it is, and links that lead
   to the repository from there. The links are looked up in [repository], as [root] may be a
   stand-in for it. *)
let guides_of_new_app ~repository ~root folder =
  let name = Filename.basename folder in
  let place = Files.relative ~from:root folder and up = Files.relative ~from:folder root in
  let read path = Files.read (Filename.concat folder path) in
  let readme = read "README.md" and agents = read "AGENTS.md" in
  let has file text part = check (Printf.sprintf "%s: %s has %S" place file part) (Str_find.contains text part) in
  check (place ^ ": README.md starts with the name") (String.starts_with ~prefix:("# " ^ name ^ "\n") readme);
  List.iter (has "README.md" readme)
    [
      "cd " ^ up ^ " ";
      "cd " ^ up ^ "/emulator\n";
      "./qubix run " ^ place;
      "./qubix test " ^ place;
      "zig-out/bin/" ^ App.identifier name;
      "cargo run -- ../" ^ place ^ "/zig-out/bin/" ^ App.identifier name;
      "`" ^ up ^ "/kit`";
    ];
  List.iter (has "AGENTS.md" agents) [ name ^ " is an app"; "./qubix test " ^ place; "`" ^ up ^ "`" ];
  check (place ^ ": AGENTS.md is short") (List.length (String.split_on_char '\n' agents) <= 40);
  let leads_somewhere target =
    let path = List.hd (String.split_on_char '#' target) and prefix = up ^ "/" in
    if String.starts_with ~prefix path then
      let path = String.sub path (String.length prefix) (String.length path - String.length prefix) in
      Sys.file_exists (Filename.concat repository path)
    else String.starts_with ~prefix:"https://" path || Sys.file_exists (Filename.concat folder path)
  in
  List.iter
    (fun text ->
      check (place ^ ": the name is filled in") (not (List.exists (Str_find.contains text) [ "my-app"; "my_app" ]));
      List.iter
        (fun target -> check (Printf.sprintf "%s: the link %s leads somewhere" place target) (leads_somewhere target))
        (List.concat_map link_targets (String.split_on_char '\n' text)))
    [ readme; agents ]

(* The commands and links stay whole when a folder has a space in its name. *)
let guide_with_spaces () =
  let filled =
    Commands.guide ~name:"pixel-pet" ~place:"../my apps/pixel-pet" ~template_kit:"../../../kit" ~kit:"../../my repo/kit"
      "cd ../../..\ncd ../../../emulator\n./qubix run apps/my-app\n[a](../../../docs/a.md) `../../../kit` my-app my_app"
  in
  check "guide with spaces"
    (filled
    = "cd '../../my repo'\ncd '../../my repo/emulator'\n./qubix run '../my apps/pixel-pet'\n[a](../../my%20repo/docs/a.md) `../../my repo/kit` pixel-pet pixel_pet")

(* A command that ./qubix new prints can be copied as it is, and a link keeps its place on the page behind a # in a folder. *)
let commands_and_links_with_odd_paths () =
  check "links" (Commands.link "../kit#1 (makers)/a?b%c/开发" = "../kit%231%20%28makers%29/a%3Fb%25c/开发");
  let filled = Commands.guide ~name:"pet" ~place:"./pet" ~template_kit:"../../../kit" ~kit:"../kit#1 (makers)/kit" in
  check "the place on the page" (filled "[a](../../../docs/a.md#keys)" = "[a](../kit%231%20%28makers%29/docs/a.md#keys)");
  let base = Filename.concat (Unix.realpath (Filename.get_temp_dir_name ())) (Printf.sprintf "qubix-spaces-%d" (Unix.getpid ())) in
  let said = Filename.concat base "said" in
  Files.make_folder base;
  let command = [ "QUBIX_ROOT=" ^ repository (); "QUBIX_CWD=" ^ base; Filename.concat (Sys.getcwd ()) "../bin/main.exe" ] in
  let status = Sys.command (Filename.quote_command "env" ~stdout:said (command @ [ "new"; "zig"; "./my-app examples/word-list" ])) in
  let text = Files.read said in
  Files.remove base;
  check ("the commands of a new app: " ^ text)
    (status = 0
    && Str_find.contains text "./qubix run './my-app examples/word-list' opens it"
    && Str_find.contains text "./qubix test './my-app examples/word-list' runs its tests")

(* ./qubix new in both modes, in each language, into a temporary folder: the starter has its
   screen and no demo, the catalogue has its demos, and every file that names the kit names it
   from the new folder. *)
let new_apps () =
  let root = repository () in
  let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-new-%d" (Unix.getpid ())) in
  Files.make_folder base;
  let has folder path = Sys.file_exists (Filename.concat folder path) in
  let names folder path text = Str_find.contains (Files.read (Filename.concat folder path)) text in
  List.iter
    (fun (language, demos) ->
      List.iter
        (fun catalogue ->
          let argument = "./" ^ language ^ if catalogue then "-catalogue" else "-counter" in
          match Commands.create ~root ~cwd:base ~language ~catalogue argument with
          | Error message -> failwith message
          | Ok folder ->
              let label = Filename.basename folder in
              check (label ^ " screen") (catalogue <> has folder (Commands.screen_file language));
              check (label ^ " demos") (catalogue = has folder demos);
              if not catalogue then begin
                List.iter (fun path -> check (label ^ " " ^ path) (has folder path)) (starter_files language);
                guides_of_new_app ~repository:root ~root folder;
                let conf = Files.read (Filename.concat folder "app.conf") in
                List.iter (fun key -> check (label ^ " conf " ^ key) (Str_find.contains conf ("\n# " ^ key ^ " = "))) [ "summary"; "author"; "licence" ];
                (* Home reads no more of it. *)
                check (label ^ " conf size") (String.length conf < App.max_conf)
              end;
              let kit = Files.relative ~from:folder (Filename.concat root "kit") in
              check (label ^ " manifest") (names folder "build.zig.zon" (Printf.sprintf ".kit = .{ .path = \"%s\" }," (Zig.zig_text kit)));
              check (label ^ " name") (names folder "app.conf" ("name = " ^ label));
              if language = "rust" then check (label ^ " crate") (names folder "Cargo.toml" (kit ^ "/bindings/rust\""));
              if language = "ocaml" then
                check (label ^ " dune") (names folder "qubix/dune" ("=../" ^ kit ^ "}/bindings") && names folder "test/dune" ("=../" ^ kit ^ "}/bindings")))
        [ false; true ])
    [ ("zig", "src/demos.zig"); ("cpp", "src/demos.cpp"); ("rust", "src/demos.rs"); ("ocaml", "src/demos.ml") ];
  Files.remove base

(* A bare name makes the app in apps/. A stand-in for the repository keeps the real one clean. *)
let new_apps_in_apps () =
  let repository = repository () in
  let root = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-root-%d" (Unix.getpid ())) in
  Files.make_folder (Filename.concat root "kit");
  Files.copy_tree ~source:(Filename.concat repository "templates/starter") ~destination:(Filename.concat root "templates/starter")
    ~change:(fun _ text -> text);
  List.iter
    (fun language ->
      match Commands.create ~root ~cwd:"/" ~language ~catalogue:false ("pixel-" ^ language) with
      | Error message -> failwith message
      | Ok folder ->
          check ("apps/ " ^ language) (folder = Filename.concat root ("apps/pixel-" ^ language));
          List.iter (fun path -> check (folder ^ " " ^ path) (Sys.file_exists (Filename.concat folder path))) (Commands.screen_file language :: starter_files language);
          guides_of_new_app ~repository ~root folder)
    [ "zig"; "cpp"; "rust"; "ocaml" ];
  Files.remove root

(* The kit in a folder with a name that no build file can take as it is, and the app beside that folder. *)
let new_apps_with_odd_paths () =
  let base = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-odd-%d" (Unix.getpid ())) in
  let root = Filename.concat base "a \"开发\" kit" in
  Files.make_folder (Filename.concat root "kit");
  Files.copy_tree ~source:(Filename.concat (repository ()) "templates/starter") ~destination:(Filename.concat root "templates/starter")
    ~change:(fun _ text -> text);
  List.iter
    (fun language ->
      match Commands.create ~root ~cwd:base ~language ~catalogue:false ("./odd-" ^ language) with
      | Error message -> failwith message
      | Ok folder ->
          let has path text = check (Printf.sprintf "%s %s" language path) (Str_find.contains (Files.read (Filename.concat folder path)) text) in
          has "build.zig.zon" {|.kit = .{ .path = "../a \"开发\" kit/kit" },|};
          if language = "rust" then has "Cargo.toml" {|qubix = { path = "../a \"开发\" kit/kit/bindings/rust" }|};
          if language = "ocaml" then
            List.iter (fun path -> has path {|(copy "../../a \"开发\" kit/kit/bindings/ocaml/|}) [ "qubix/dune"; "test/dune" ])
    [ "zig"; "cpp"; "rust"; "ocaml" ];
  (* A template with too long an app.conf makes no app that Home would miss. *)
  let conf = Filename.concat root "templates/starter/zig/app.conf" in
  Files.write conf (Files.read conf ^ "# " ^ String.make App.max_conf 'x' ^ "\n");
  check "a new app with a long app.conf"
    (match Commands.create ~root ~cwd:base ~language:"zig" ~catalogue:false "./long" with Error text -> Str_find.contains text "reads 2048 at most" | Ok _ -> false);
  Files.remove base

(* A line such as <!-- from ../kit/examples/tools/app.zig --> just before a code sample in a guide
   names the file it comes from, relative to docs. *)
let marker line =
  let line = String.trim line and prefix = "<!-- from " and suffix = " -->" in
  if String.starts_with ~prefix line && String.ends_with ~suffix line then
    Some (String.sub line (String.length prefix) (String.length line - String.length prefix - String.length suffix))
  else None

(* Runs of lines without a blank one. *)
let paragraphs lines =
  let finish current all = if current = [] then all else List.rev current :: all in
  let rec go current all = function
    | [] -> List.rev (finish current all)
    | line :: rest -> if String.trim line = "" then go [] (finish current all) rest else go (line :: current) all rest
  in
  go [] [] lines

(* Whether a sample is in a file: each of its paragraphs, in order, as whole lines that all have
   the same indentation more. So a sample may leave out what is between its paragraphs, but no
   line of it can differ from the file. *)
let found_in file sample =
  let file = Array.of_list file in
  let fits indent at paragraph =
    at + List.length paragraph <= Array.length file
    && List.for_all Fun.id (List.mapi (fun i line -> file.(at + i) = indent ^ line) paragraph)
  in
  let rec place indent from paragraph =
    if from >= Array.length file then None else if fits indent from paragraph then Some from else place indent (from + 1) paragraph
  in
  let rec rest indent from = function
    | [] -> true
    | paragraph :: others -> (
        match place indent from paragraph with Some at -> rest indent (at + List.length paragraph) others | None -> false)
  in
  match paragraphs sample with
  | ((first :: _) :: _) as all ->
      let starts at line =
        String.ends_with ~suffix:first line
        &&
        let indent = String.sub line 0 (String.length line - String.length first) in
        String.trim indent = "" && rest indent at all
      in
      List.exists Fun.id (List.mapi starts (Array.to_list file))
  | _ -> false

(* The code samples of a guide in docs that name their file still match it, so the guide can't
   drift from the examples and starters it shows. *)
let samples guide =
  let guide = List.fold_left Filename.concat (repository ()) [ "docs"; guide ] in
  let docs = Filename.dirname guide in
  let lines = Array.of_list (String.split_on_char '\n' (Files.read guide)) in
  let fence at = at < Array.length lines && String.starts_with ~prefix:"```" lines.(at) in
  let rec body at taken = if at >= Array.length lines || fence at then List.rev taken else body (at + 1) (lines.(at) :: taken) in
  let checked = ref 0 in
  Array.iteri
    (fun at line ->
      match marker line with
      | None -> ()
      | Some path ->
          let label = Printf.sprintf "the sample at %s:%d matches %s" guide (at + 2) path in
          let file = Filename.concat docs path in
          check label (fence (at + 1) && Sys.file_exists file);
          check label (found_in (String.split_on_char '\n' (Files.read file)) (body (at + 2) []));
          incr checked)
    lines;
  check (guide ^ " has samples that name their file") (!checked > 0)

let sample_rules () =
  check "a sample that differs is found" (not (found_in [ "a"; "  b"; "c" ] [ "a"; "b" ]));
  check "a sample may leave lines out between paragraphs" (found_in [ "  a"; "  x"; "  b" ] [ "a"; ""; "b" ])

(* The pieces of a line between pairs of backquotes, as Markdown shows them as code. *)
let code_spans line =
  let rec go from found =
    match String.index_from_opt line from '`' with
    | None -> List.rev found
    | Some start -> (
        match String.index_from_opt line (start + 1) '`' with
        | None -> List.rev found
        | Some stop -> go (stop + 1) (String.sub line (start + 1) (stop - start - 1) :: found))
  in
  go 0 []

(* The lines of docs/2-making-apps/10-component-reference.md under a heading, up to the next heading. *)
let section lines heading =
  let rec skip = function [] -> [] | line :: rest -> if line = heading then take rest [] else skip rest
  and take lines kept =
    match lines with [] -> List.rev kept | line :: rest -> if String.starts_with ~prefix:"#" line then List.rev kept else take rest (line :: kept)
  in
  skip lines

(* The lines after one that is [first], up to one that starts with [last]. *)
let section_until lines first last =
  let rec skip = function [] -> [] | line :: rest -> if line = first then take rest else skip rest
  and take = function [] -> [] | line :: rest -> if String.starts_with ~prefix:last line then [] else line :: take rest in
  skip lines

(* A name without the "ui." or "b." that the reference writes before a component. *)
let bare name =
  List.fold_left
    (fun name prefix ->
      if String.starts_with ~prefix name then String.sub name (String.length prefix) (String.length name - String.length prefix) else name)
    name [ "ui."; "b." ]

(* The component reference of docs/2-making-apps/10-component-reference.md can't drift from the kit: each piece of code
   in a row is in a file that the row links to, its names without "ui." or "b.", and every
   component of the Ui and every control state has a row. *)
let reference () =
  let root = repository () in
  let docs = List.fold_left Filename.concat root [ "docs"; "2-making-apps" ] in
  let read_lines path = String.split_on_char '\n' (Files.read (Filename.concat root path)) in
  let rows =
    List.filter (String.starts_with ~prefix:"| [")
      (section (String.split_on_char '\n' (Files.read (Filename.concat docs "10-component-reference.md"))) "# Component Reference")
  in
  check "the component reference has rows" (List.length rows > 20);
  let named = ref [] in
  List.iter
    (fun row ->
      let sources = List.map (fun target -> Files.read (Filename.concat docs target)) (link_targets row) in
      check ("a row links its source: " ^ row) (sources <> []);
      let first = match String.split_on_char '|' row with _ :: cell :: _ -> cell | _ -> "" in
      let found text = List.exists (fun source -> Str_find.contains source text) sources in
      List.iter
        (fun name ->
          named := name :: !named;
          check (Printf.sprintf "the reference names %s, which its source has" name) (found (bare name)))
        (code_spans first);
      List.iter
        (fun code -> check (Printf.sprintf "the reference's %S is in the source its row links to" code) (found code))
        (code_spans (String.sub row (String.length first + 1) (String.length row - String.length first - 1))))
    rows;
  let components =
    List.filter_map
      (fun line ->
        match String.split_on_char ' ' (String.trim line) with
        | [ "pub"; "const"; name; "="; value ] when name.[0] >= 'a' && name.[0] <= 'z' && String.contains value '.' -> Some ("ui." ^ name)
        | _ -> None)
      (List.filter (String.starts_with ~prefix:"    pub const ") (read_lines "kit/ui/ui.zig"))
  in
  let states =
    List.filter_map
      (fun line ->
        match String.split_on_char ' ' line with
        | "pub" :: "const" :: name :: _ when String.ends_with ~suffix:"State" name -> Some name
        | _ -> None)
      (read_lines "kit/kit.zig")
  in
  let layers = [ "ui.dialog"; "ui.confirmation"; "ui.notification"; "ui.sheet"; "ui.popover"; "ui.menuLayer" ] in
  let others = [ "Confirmation"; "Form"; "Navigation"; "MenuApp"; "TextField"; "Bindings"; "HeldKeys" ] in
  check "the Ui's components are read from ui.zig" (List.mem "ui.listWindow" components);
  check "the control states are read from kit.zig" (List.mem "SliderState" states);
  List.iter (fun name -> check ("the component reference has a row for " ^ name) (List.mem name !named)) (components @ states @ layers @ others)

(* A heading as GitHub names it in a link. Letters beyond ASCII stay as they are. *)
let slug heading =
  (* [text](target) is only its text. *)
  let rec plain text =
    match String.index_opt text '[' with
    | None -> text
    | Some start -> (
        match (String.index_from_opt text start ']', String.index_from_opt text start ')') with
        | Some stop, Some last when stop + 1 < last && text.[stop + 1] = '(' ->
            String.sub text 0 start ^ String.sub text (start + 1) (stop - start - 1) ^ plain (String.sub text (last + 1) (String.length text - last - 1))
        | _ -> text)
  in
  String.trim (plain heading) |> String.lowercase_ascii |> String.to_seq
  |> Seq.filter_map (function ' ' -> Some '-' | ('a' .. 'z' | '0' .. '9' | '-' | '_' | '\128' .. '\255') as letter -> Some letter | _ -> None)
  |> String.of_seq

let slugs () =
  check "a slug" (slug "What `push` changes, and why?" = "what-push-changes-and-why");
  check "a slug of a link" (slug "The [kit](kit.md) here" = "the-kit-here")

(* The lines of a document outside its blocks of code. *)
let prose path =
  let inside = ref false in
  List.filter
    (fun line ->
      let is_fence = String.starts_with ~prefix:"```" (String.trim line) in
      if is_fence then inside := not !inside;
      not (is_fence || !inside))
    (String.split_on_char '\n' (Files.read path))

(* The anchors of a document. The second heading of the same name ends with -1. *)
let anchors path =
  List.fold_left
    (fun found line ->
      match String.index_opt line ' ' with
      | Some space when space > 0 && String.for_all (( = ) '#') (String.sub line 0 space) ->
          let name = slug (String.sub line space (String.length line - space)) in
          let count = List.length (List.filter (fun (first, _) -> first = name) found) in
          (name, if count = 0 then name else Printf.sprintf "%s-%d" name count) :: found
      | _ -> found)
    [] (prose path)
  |> List.map snd

(* The targets of all links of a line, with their anchors. *)
let all_links line =
  let rec go from found =
    match String.index_from_opt line from ']' with
    | Some at when at + 1 < String.length line && line.[at + 1] = '(' -> (
        match String.index_from_opt line at ')' with
        | Some stop -> go stop (String.sub line (at + 2) (stop - at - 2) :: found)
        | None -> found)
    | Some at -> go (at + 1) found
    | None -> found
  in
  go 0 []

(* The README of an app of Home, about its code. The languages share one folder, and the Catalogue is a template
   without one. *)
let readme_of ~languages = function
  | "catalogue" -> None
  | app -> Some (Printf.sprintf "apps/%s/README.md" (if List.mem app languages then "python" else app))

let user_pages = "docs/1-using-qubix-os/6-apps"
let design_pages = "docs/3-changing-qubix-os/4-apps"

(* The pages that an app needs: the folder of each, and the end of its name after its place, such as music for 04-music.md. Some
   apps share one. *)
let pages_of ~languages = function
  (* Settings has pages of its own for the user. *)
  | "settings" -> [ (design_pages, "settings") ]
  | "catalogue" -> [ ("docs/2-making-apps", "demo-catalogue") ]
  | ("ssh" | "tailscale" | "network") as app -> [ (user_pages, app); (design_pages, "network-ssh-and-tailscale") ]
  | "trace" | "bank-shot" | "key-lab" | "christmas-tree" | "firework" | "snake" | "road-fighter" | "tank-battle"
  | "starwave" | "brickfall" | "apex" | "gridlock" | "overclock" ->
      [ (user_pages, "games"); (design_pages, "games") ]
  | app ->
      let page = if List.mem app languages then "programming-languages" else app in
      [ (user_pages, page); (design_pages, page) ]

(* The apps of Home that Qubix OS brings, by its own lists. An app that a developer has made in apps/ isn't one of them, and
   needs no page here. *)
let apps_of_home ~root = List.filter (fun name -> not (List.mem name [ "system"; "pinyin" ])) (App.names_of_system ~root)
let languages ~root = listed_in_build ~root "const languages"

(* What the documents of the apps of Home lack. *)
let missing_pages ~root =
  let languages = languages ~root in
  let at path = Filename.concat root path in
  let has_page folder name = Array.exists (fun file -> Filename.check_suffix file ("-" ^ name ^ ".md")) (Sys.readdir (at folder)) in
  List.concat_map
    (fun app ->
      (match readme_of ~languages app with
      | Some readme when not (Sys.file_exists (at readme)) -> [ Printf.sprintf "%s is missing" readme ]
      | _ -> [])
      @ List.filter_map
          (fun (folder, name) -> if has_page folder name then None else Some (Printf.sprintf "%s has no page for %s" folder app))
          (pages_of ~languages app))
    (apps_of_home ~root)

(* A page of an app of Home that goes is missed, and an app that somebody makes in apps/ needs none. A stand-in for the
   repository has the lists, and only the names of the pages. *)
let documents_with_an_own_app () =
  let repository = repository () in
  let root = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-pages-%d" (Unix.getpid ())) in
  let at path = Filename.concat root path in
  let put path text =
    Files.make_folder (Filename.dirname (at path));
    Files.write (at path) text
  in
  List.iter (fun path -> put path (Files.read (Filename.concat repository path))) [ "system/apps.zig"; "build.zig" ];
  List.iter
    (fun folder -> Array.iter (fun name -> put (folder ^ "/" ^ name) "") (Sys.readdir (Filename.concat repository folder)))
    [ user_pages; design_pages; "docs/2-making-apps" ];
  List.iter (fun readme -> put readme "") (List.filter_map (readme_of ~languages:(languages ~root)) (apps_of_home ~root));
  Files.make_folder (at "kit");
  Files.copy_tree ~source:(Filename.concat repository "templates/starter/zig") ~destination:(at "templates/starter/zig") ~change:(fun _ text -> text);
  check "every page is there" (missing_pages ~root = []);
  (match Commands.create ~root ~cwd:root ~language:"zig" ~catalogue:false "test" with Ok _ -> () | Error text -> failwith text);
  Sys.remove (at "apps/test/README.md");
  check "an own app needs none" (Sys.file_exists (at "apps/test/app.conf") && missing_pages ~root = []);
  let without path expected =
    let away = at "away.md" in
    Sys.rename (at path) away;
    check (path ^ " is missed") (missing_pages ~root = expected);
    Sys.rename away (at path)
  in
  without (user_pages ^ "/03-calculator.md") [ user_pages ^ " has no page for calculator" ];
  without (design_pages ^ "/17-calculator.md") [ design_pages ^ " has no page for calculator" ];
  without "apps/calculator/README.md" [ "apps/calculator/README.md is missing" ];
  without (user_pages ^ "/22-programming-languages.md") (List.map (fun name -> user_pages ^ " has no page for " ^ name) (languages ~root));
  without "docs/2-making-apps/09-demo-catalogue.md" [ "docs/2-making-apps has no page for catalogue" ];
  Files.remove root

(* Every link of the documents leads somewhere, and every page can be reached from docs/README.md. Every
   app of Home has its pages and a README about its code. *)
let documents () =
  let root = repository () in
  let at path = Filename.concat root path in
  let rec pages folder =
    List.concat_map
      (fun name ->
        let path = folder ^ "/" ^ name in
        if Sys.is_directory (at path) then pages path else if Filename.check_suffix name ".md" then [ path ] else [])
      (List.sort compare (Array.to_list (Sys.readdir (at folder))))
  in
  let pages = pages "docs" in
  List.iter (fun missing -> check missing false) (missing_pages ~root);
  let readmes = List.sort_uniq compare (List.filter_map (readme_of ~languages:(languages ~root)) (apps_of_home ~root)) in
  let linked = ref [ "docs/README.md" ] in
  let rec tidy = function
    | [] -> []
    | ".." :: rest -> ".." :: tidy rest
    | _ :: ".." :: rest -> tidy rest
    | part :: rest -> ( match tidy rest with ".." :: after -> after | after -> part :: after)
  in
  List.iter
    (fun page ->
      List.iter
        (fun link ->
          if not (Str_find.contains link ":") then (
            let target, anchor = match String.index_opt link '#' with Some i -> (String.sub link 0 i, String.sub link (i + 1) (String.length link - i - 1)) | None -> (link, "") in
            let path = if target = "" then page else String.concat "/" (tidy (String.split_on_char '/' (Filename.dirname page ^ "/" ^ target))) in
            let path = if String.starts_with ~prefix:"./" path then String.sub path 2 (String.length path - 2) else path in
            check (Printf.sprintf "%s links to %s, which is there" page link) (Sys.file_exists (at path));
            if path <> page then linked := path :: !linked;
            if anchor <> "" && Filename.check_suffix path ".md" then check (Printf.sprintf "%s links to the heading %s" page link) (List.mem anchor (anchors (at path)))))
        (List.concat_map all_links (prose (at page))))
    ([ "README.md"; "AGENTS.md" ] @ readmes @ pages);
  (* A page at an old address only leads to the new one. *)
  let has_moved page = Str_find.contains (Files.read (at page)) "This page has moved: " in
  List.iter (fun page -> check (page ^ " is linked from another document") (List.mem page !linked || has_moved page)) pages

(* docs/2-making-apps/06-qubix-command.md has every command that ./qubix lists, and the messages it explains are ones the
   command prints. *)
let guide () =
  let root = repository () in
  let read path = Files.read (Filename.concat root path) in
  let doc = read "docs/2-making-apps/06-qubix-command.md" in
  let starts_with_letter text = text <> "" && text.[0] >= 'a' && text.[0] <= 'z' in
  let commands =
    List.filter_map
      (fun line ->
        if String.starts_with ~prefix:"  " line && String.length line > 2 && line.[2] <> ' ' then
          List.nth_opt (String.split_on_char ' ' line) 2 |> Fun.flip Option.bind (fun name -> if starts_with_letter name then Some name else None)
        else None)
      (section_until (String.split_on_char '\n' (read "scripts/qubix/bin/main.ml")) "let usage =" "(* The launcher")
  in
  check "the help lists the commands" (List.mem "install" commands && List.mem "screenshot" commands);
  List.iter (fun name -> check ("docs/2-making-apps/06-qubix-command.md has ./qubix " ^ name) (Str_find.contains doc ("| `./qubix " ^ name))) commands;
  let source = String.concat "\n" (List.map (fun file -> read ("scripts/qubix/lib/" ^ file)) [ "app.ml"; "commands.ml"; "device.ml"; "installed.ml" ]) in
  List.iter
    (fun message ->
      check ("docs/2-making-apps/06-qubix-command.md explains: " ^ message) (Str_find.contains doc message);
      check ("the command still says: " ^ message) (Str_find.contains source message))
    [
      "adb isn't on this computer's PATH."; "There is no device on ADB."; "More than one device is on ADB: "; "Qubix isn't on the device yet.";
      "Qubix isn't running on the device, so the keys would go to the stock launcher."; " comes with Qubix OS, so it isn't installed on its own.";
      "OCaml apps have no build for the device yet."; "There is no app in "; " has no app.conf."; " isn't a valid name."; " already exists.";
      "There is no folder for installed apps, "; " isn't a regular file."; " isn't on ADB any more, "; "The test copy didn't start."; "Another program keeps the screen: "; "The test copy still runs after 20 seconds and keeps the screen.";
    ]

let device () =
  check "where" (Device.parse_where "pi /home/pi\n" = Ok ("pi", "/home/pi"));
  check "where error" (Result.is_error (Device.parse_where "sh: runuser: not found"));
  check "frame" (Result.is_ok (Device.screenshot_png (String.make Device.frame_size '\000')));
  check "ctrl+c" (Device.parse_press "ctrl+c" = Ok { Device.keys = [ 29; 46 ]; hold_ms = 30 });
  check "hold" (Device.parse_press "esc:800" = Ok { Device.keys = [ 1 ]; hold_ms = 800 });
  check "slash" (Device.parse_press "/" = Ok { Device.keys = [ 92 ]; hold_ms = 30 });
  check "plus" (Device.parse_press "+" = Ok { Device.keys = [ 72 ]; hold_ms = 30 });
  check "colon" (Device.parse_press ":" = Ok { Device.keys = [ 80 ]; hold_ms = 30 });
  check "held colon" (Device.parse_press "::800" = Ok { Device.keys = [ 80 ]; hold_ms = 800 });
  check "no hold time" (Result.is_error (Device.parse_press "esc:"));
  check "capital" (Device.parse_press "A" = Ok { Device.keys = [ 42; 30 ]; hold_ms = 30 });
  check "page up" (Device.parse_press "fn+l" = Ok { Device.keys = [ 389; 104 ]; hold_ms = 30 });
  check "delete" (Device.parse_press "ctrl+fn+backspace" = Ok { Device.keys = [ 29; 389; 111 ]; hold_ms = 30 });
  check "switch key" (Device.parse_press "fn+tab" = Ok { Device.keys = [ 389; 15 ]; hold_ms = 30 });
  check "unknown key" (Result.is_error (Device.parse_press "ctrl+nope"));
  let press = Device.event 1 28 1 in
  check "event" (String.length press = 24 && press.[16] = '\001' && press.[18] = '\028' && press.[20] = '\001');
  check "short frame" (Result.is_error (Device.screenshot_png (String.make 100 '\000')));
  (* The script runs on the device, where nothing checks it before it runs. *)
  let path = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-device-test-%d.sh" (Unix.getpid ())) in
  Files.write path Device.script;
  let status = Sys.command (Filename.quote_command "sh" [ "-n"; path ]) in
  Sys.remove path;
  check "script syntax" (status = 0)

(* Calls [act] without [tools] on the PATH, as on a system that lacks their package. Links to all other programs take the place of the folders. *)
let without_tools ~at tools act =
  let path = Sys.getenv "PATH" in
  let bare = at [ "bare" ] in
  Files.make_folder bare;
  List.iter
    (fun folder ->
      let names = try Sys.readdir folder with Sys_error _ -> [||] in
      Array.iter
        (fun name ->
          let link = Filename.concat bare name in
          if (not (List.mem name tools)) && Files.kind link = Files.Nothing then Unix.symlink (Filename.concat folder name) link)
        names)
    (String.split_on_char ':' path);
  Unix.putenv "PATH" bare;
  act ();
  Unix.putenv "PATH" path;
  Files.remove bare

(* All the ways in which nobody can tell what runs. The stand-ins for the tools end with the status in the file of their name. *)
let with_broken_tools ~at tools act =
  List.iter
    (fun tool ->
      without_tools ~at [ tool ] (fun () -> act (tool ^ " is missing"));
      List.iter
        (fun status ->
          Files.write (at [ tool ^ "-status" ]) status;
          act (tool ^ " ends with " ^ status);
          Sys.remove (at [ tool ^ "-status" ]))
        [ "2"; "3"; "126" ])
    tools

(* Stand-ins for adb, zig and the device's getent and pgrep, so that the script really runs, on
   a folder of this computer. No test may reach a real device: their folder comes first on
   the PATH, and the programs of the system after it have no adb. *)
let fake_programs =
  [
    ( "adb",
      {|if [ "$1" = -s ]; then
  # As adb itself: it knows only what is connected. What a device gets is written down with its name.
  serial=$2; shift 2
  echo "$serial $1" >>"$FAKE/called"
  grep -q "^$serial	device$" "$FAKE/devices" || { echo "adb: device '$serial' not found" >&2; exit 1; }
elif [ "$1" != devices ]; then echo "nobody $1" >>"$FAKE/called"; fi
# What a push does while a test copy still runs, but for the two questions before it.
if [ -e "$FAKE/running" ]; then case "$*" in devices | "shell sh -s -- 'where'" | "shell sh -s -- 'end'") ;; *) echo "$*" >>"$FAKE/early" ;; esac; fi
case "$1" in
devices) printf 'List of devices attached\n'; cat "$FAKE/devices" ;;
shell) shift; echo "$*" >>"$FAKE/calls"; exec sh -c "$*" ;;
push) if [ -e "$FAKE/breaks" ] && [ "$2" = --sync ]; then cp "$3/qubix-system" "$4/bin"; exit 1; fi
  if [ -e "$FAKE/leaves" ]; then rm "$FAKE/leaves"; : >"$FAKE/devices"; exit 1; fi
  [ "$2" != --sync ] || { cp -R "$3" "$4"; exit; }; [ ! -e "$FAKE/full" ] && cp "$2" "$3" ;;
exec-out) head -c 108800 /dev/zero ;;
*) exit 1 ;;
esac|} );
    (* The test copy may start or end during a build, and another device may take the place of the first. *)
    ("zig", {|echo "$*" >>"$FAKE/built"; mkdir -p zig-out/device; echo new >zig-out/device/pet
if [ -e "$FAKE/swap" ]; then mv "$FAKE/swap" "$FAKE/devices"; fi
if [ -e "$FAKE/ends" ]; then rm "$FAKE/ends" "$FAKE/running"; fi|});
    (* macOS has no flock. *)
    ("flock", {|[ "$1" = 9 ]|});
    ("mv", {|if [ -e "$FAKE/stuck" ]; then case "$1" in */incoming.*) echo "mv: no space" >&2; exit 1 ;; esac; fi; exec /bin/mv "$@"|});
    ("getent", {|echo "$2:x:1000:1000::$FAKE/user:/bin/sh"|});
    (* The test copy and the installed Qubix OS are asked for by their paths. *)
    ( "pgrep",
      {|if [ -e "$FAKE/pgrep-status" ]; then exit "$(cat "$FAKE/pgrep-status")"; fi
[ "$1" = -f ] || exit 1
case "$2" in
"^$FAKE/user/qubix-dev/bin/qubix-system") [ -e "$FAKE/running" ] && echo 7 ;;
"^$FAKE/package/qubix-system") [ -e "$FAKE/installed-running" ] ;;
*) exit 1 ;;
esac|} );
    (* As the real one, it takes the package of a repository in place of a file with the same version. The file "needs" names what else the
       package needs. *)
    ( "apt-get",
      {|echo "$*" >>"$FAKE/apt"
if [ -e "$FAKE/refuse" ]; then echo "E: held" >&2; exit 100; fi
case " $* " in
*" --simulate "*) for one in $(cat "$FAKE/needs" 2>/dev/null) qubix-os; do echo "Inst $one (1.0 Debian:13/stable [arm64])"; done ;;
*" $(cat "$FAKE/needs" 2>/dev/null) ") if [ -e "$FAKE/hook" ]; then echo "E: hook" >&2; exit 100; fi; rm "$FAKE/needs" ;;
*) echo "of the repository" >"$FAKE/unpacked" ;;
esac|} );
    ("dpkg", {|case "$*" in *"--force-confold --configure -a") : >"$FAKE/configured"; exit 1 ;; esac
for file; do :; done; cat "$file" >"$FAKE/unpacked"; cat >>"$FAKE/unpacked"; echo "Setting up"; echo "Restart the device once, so that it works."|});
    ("journalctl", {|echo "the log of the installed one"|});
    ("systemd-run", {|echo "$*" >"$FAKE/started"; : >"$FAKE/running"|});
    ("pkill", {|if [ -e "$FAKE/pkill-status" ]; then exit "$(cat "$FAKE/pkill-status")"; fi
[ "$2" = "^$FAKE/user/qubix-dev/bin/qubix-system" ] && [ ! -e "$FAKE/stubborn" ] && rm "$FAKE/running"|});
    ("sleep", ":");
    ("ls", {|if [ "$*" = "-l /proc/7/fd" ]; then echo "5 -> /dev/fb0"; else exec /bin/ls "$@"; fi|});
  ]

let device_apps () =
  let fake = Filename.concat (Unix.realpath (Filename.get_temp_dir_name ())) (Printf.sprintf "qubix-fake-%d" (Unix.getpid ())) in
  let at = List.fold_left Filename.concat fake in
  let is label expected result =
    let text = match result with Ok text -> text | Error text -> "error: " ^ text in
    check (Printf.sprintf "%s: %S" label text) (Str_find.contains text expected)
  in
  Files.make_folder (at [ "path" ]);
  Files.make_folder (at [ "empty" ]);
  Files.make_folder (at [ "user" ]);
  List.iter
    (fun (name, text) ->
      Files.write (at [ "path"; name ]) ("#!/bin/sh\n" ^ text ^ "\n");
      Unix.chmod (at [ "path"; name ]) 0o755)
    fake_programs;
  let app name language =
    Files.make_folder (at [ "apps"; name ]);
    Files.write (at [ "apps"; name; "app.conf" ]) (Printf.sprintf "name = %s\nlanguage = %s\n" name language)
  in
  app "pet" "zig";
  app "calculator" "zig";
  app "camel" "ocaml";
  Files.write (at [ "apps"; "pet"; "icon.txt" ]) "icon";
  let path = Sys.getenv "PATH" in
  Unix.putenv "FAKE" fake;
  Unix.putenv "ANDROID_SERIAL" "";
  Unix.putenv "QUBIX_DEVICE_UID" (string_of_int (Unix.getuid ()));
  Unix.putenv "QUBIX_DEVICE_PACKAGE" (at [ "package" ]);
  let install name = Device.install ~root:fake ~cwd:fake name in
  let installed () = Device.apps () |> Result.map (fun (_, _, names) -> "[" ^ String.concat " " names ^ "]") in
  let there = [ "user"; "qubix-dev"; "home"; ".local"; "share"; "qubix"; "apps"; "pet" ] in

  Unix.putenv "PATH" (at [ "empty" ]);
  is "no adb" "error: adb isn't on this computer's PATH" (install "pet");
  Unix.putenv "PATH" (at [ "path" ] ^ ":/usr/bin:/bin:/usr/sbin");
  let devices text = Files.write (at [ "devices" ]) text in
  devices "";
  is "no device" "error: There is no device on ADB." (install "pet");
  devices "one\tunauthorized\n";
  is "unauthorized" "adb calls it unauthorized" (install "pet");
  devices "one\tdevice\ntwo\tdevice\n";
  is "two devices" "More than one device is on ADB: one, two" (install "pet");
  Unix.putenv "ANDROID_SERIAL" "two";
  is "a chosen device" "error: Qubix isn't on the device yet" (install "pet");
  Unix.putenv "ANDROID_SERIAL" "three";
  is "a wrong choice" "ANDROID_SERIAL names three" (install "pet");
  Unix.putenv "ANDROID_SERIAL" "";
  devices "one\tdevice\n";
  is "nothing there" "error: Qubix isn't on the device yet" (install "pet");
  is "no log" "error: Qubix isn't on the device yet" (Device.log ());
  is "nothing to stop" "Qubix isn't running." (Device.stop ());
  is "an empty device" "[]" (installed ());
  check "nothing is built for a device that can't take it" (not (Sys.file_exists (at [ "built" ])));

  (* Without an answer about what runs, nothing is built, sent, started or ended, and the device stays as it is. *)
  let rec tree path =
    match Files.kind path with
    | Files.Folder -> path :: List.concat_map (fun name -> tree (Filename.concat path name)) (List.sort compare (Array.to_list (Sys.readdir path)))
    | Files.File -> [ path ^ ": " ^ Files.read path ]
    | _ -> [ path ]
  in
  let nobody_knows () =
    let state () = (tree (at [ "user" ]), Sys.file_exists (at [ "running" ])) in
    let before = state () in
    let refused commands broken =
      List.iter (fun name -> Files.remove (at [ name ])) [ "built"; "started"; "called" ];
      List.iter
        (fun (command, act) -> is (command ^ ", and " ^ broken) "error: It can't be known whether Qubix OS runs on the device, as pgrep " (act ()))
        commands;
      check ("nothing is built or started, and " ^ broken) (not (Sys.file_exists (at [ "built" ]) || Sys.file_exists (at [ "started" ])));
      check ("nothing is sent, and " ^ broken) (not (Str_find.contains (Files.read (at [ "called" ])) " push"));
      check ("the device is as it was, and " ^ broken) (state () = before)
    in
    let push app () = Device.push ~root:fake ~cwd:fake app in
    let commands =
      [
        ("a push", push None); ("a push with an app", push (Some "pet")); ("an install", fun () -> install "pet"); ("an uninstall", fun () -> Device.uninstall "pet");
        ("the apps", installed); ("a stop", Device.stop); ("the log", Device.log);
      ]
    in
    let key any () = Device.key ~any [ "a" ] |> Result.map (fun () -> "") in
    with_broken_tools ~at [ "pgrep" ] (fun broken ->
        refused (("keys", key false) :: commands) broken;
        is "keys for whatever reads them" "error: adb shell sh -s failed" (key true ()));
    without_tools ~at [ "pkill" ] (fun () -> refused commands "pkill is missing")
  in
  nobody_knows ();

  Files.make_folder (at [ "user"; "qubix-dev"; "bin" ]);
  List.iter
    (fun name ->
      Files.write (at [ "user"; "qubix-dev"; "bin"; name ]) "";
      Unix.chmod (at [ "user"; "qubix-dev"; "bin"; name ]) 0o755)
    [ "qubix-system"; "qubix-calculator" ];
  is "a built-in app" "calculator comes with Qubix OS" (install "calculator");
  is "an OCaml app" "OCaml apps have no build for the device yet" (install "camel");
  is "an unknown app" "There is no app in" (install "nope");
  let conf = Files.read (at [ "apps"; "pet"; "app.conf" ]) in
  Files.write (at [ "apps"; "pet"; "app.conf" ]) ("# " ^ String.make 2048 'x' ^ "\n" ^ conf);
  is "a long app.conf" "error: app.conf has " (install "pet");
  is "also for a push" "error: app.conf has " (Device.push ~root:fake ~cwd:fake (Some "pet"));
  Files.remove (at [ "built" ]);
  Files.write (at [ "apps"; "pet"; "app.conf" ]) conf;
  is "install" "Installed pet on the device, in the test copy. Home shows it after the built-in pages when the test copy starts" (install "pet");
  check "only the app is built" (Files.read (at [ "built" ]) = "build device\n");
  check "its files are there" (List.map (fun file -> Files.read (at (there @ [ file ]))) [ "app"; "icon.txt" ] = [ "new\n"; "icon" ]);
  check "only the user may change it" (List.for_all (fun path -> (Unix.stat (at path)).st_perm land 0o022 = 0) [ there; there @ [ "app" ]; there @ [ "icon.txt" ] ]);
  check "it can run" ((Unix.stat (at (there @ [ "app" ]))).st_perm land 0o111 = 0o111);
  let names path = List.sort compare (Array.to_list (Sys.readdir (at path))) in
  let work = [ "user"; "qubix-dev"; "home"; ".local"; "share"; "qubix"; ".qubix-install" ] in
  let nothing_left label = check label (names [ "user"; "qubix-dev" ] = [ "bin"; "home" ] && names work = [ "lock" ]) in
  nothing_left "nothing is left beside it";
  is "apps" "[pet]" (installed ());

  Files.write (at (there @ [ "app" ])) "old";
  Files.write (at [ "full" ]) "";
  is "a failed send" "error: adb push" (install "pet");
  check "a failed send keeps the old app" (Files.read (at (there @ [ "app" ])) = "old");
  nothing_left "and nothing of the new one";
  Sys.remove (at [ "full" ]);
  Files.write (at [ "stuck" ]) "";
  is "a move that fails" "error: The device couldn't put pet in its place" (install "pet");
  check "the old app comes back" (Files.read (at (there @ [ "app" ])) = "old");
  nothing_left "nothing is left of a move that failed";
  Sys.remove (at [ "stuck" ]);

  (* Two at once: each has a folder of its own. One that was interrupted goes after an hour. *)
  let serial = "one" in
  let receive () = Device.on_device ~serial [ "receive" ] |> Result.get_ok in
  let first = receive () and second = receive () in
  check "a folder for each" (first <> second && Sys.is_directory first && Sys.is_directory second);
  Unix.utimes first 1. 1.;
  Files.remove (receive ());
  check "only the old one goes" ((not (Sys.file_exists first)) && Sys.file_exists second);
  Files.remove second;

  (* The device went off after the old version moved out. *)
  Unix.rename (at there) (at (work @ [ "old-pet" ]));
  Files.make_folder (at (work @ [ "gone-tree" ]));
  is "it comes back with the next command" "[pet]" (installed ());
  check "as it was" (Files.read (at (there @ [ "app" ])) = "old");
  nothing_left "nothing is left of the interruption";
  Files.make_folder (at (work @ [ "old-pet" ]));
  is "the app is there already" "[pet]" (installed ());
  nothing_left "so the version from before goes";

  (* A damaged version with the name of the app never costs the one that waits. *)
  let program_there = at (there @ [ "app" ]) in
  List.iter
    (fun (what, damage) ->
      let damaged_beside () =
        Unix.rename (at there) (at (work @ [ "old-pet" ]));
        Files.make_folder (at there);
        Files.write (at (there @ [ "app.conf" ])) "name = pet\n";
        Files.write program_there "damaged";
        Unix.chmod program_there 0o755;
        damage ()
      in
      let waits label = check (what ^ ": " ^ label) (Files.read (at (work @ [ "old-pet"; "app" ])) = "old" && names work = [ "lock"; "old-pet" ]) in
      damaged_beside ();
      is what "[]" (installed ());
      waits "the version from before waits";
      is what "Uninstalled pet from the device" (Device.uninstall "pet");
      is what "[pet]" (installed ());
      check (what ^ ": it is back") (Files.read program_there = "old");
      damaged_beside ();
      Files.write (at [ "stuck" ]) "";
      is what "error: The device couldn't put pet in its place" (install "pet");
      waits "it waits after an install that fails";
      Sys.remove (at [ "stuck" ]);
      is (what ^ ": installing repairs it") "Installed pet on the device" (install "pet");
      check (what ^ ": the new one is there") (Files.read program_there = "new\n");
      nothing_left (what ^ ": and nothing waits");
      Files.write program_there "old")
    [
      ("no program", fun () -> Sys.remove program_there); ("a folder in its place", fun () -> Sys.remove program_there; Files.make_folder program_there);
      ("an empty program", fun () -> Files.write program_there ""); ("a program that may not run", fun () -> Unix.chmod program_there 0o644);
      ("a link in its place", fun () -> Sys.remove program_there; Unix.symlink "/bin/sh" program_there);
      ("a long app.conf", fun () -> Files.write (at (there @ [ "app.conf" ])) ("name = pet\n#" ^ String.make 2048 'x'));
    ];

  (* Something else has the place of a version that waits. *)
  let apps_there = List.rev (List.tl (List.rev there)) in
  Unix.rename (at there) (at (work @ [ "old-pet" ]));
  Files.make_folder (at there);
  Files.write (at (there @ [ "notes.txt" ])) "mine";
  is "a folder in the way" "[]" (installed ());
  Files.remove (at there);
  Unix.symlink (at [ "linked" ]) (at there);
  is "a link in the way" "pet wasn't installed, as an older version of it still waits in " (install "pet");
  check "it waits" (Files.read (at (work @ [ "old-pet"; "app" ])) = "old" && Files.kind (at there) = Files.Link);
  Files.remove (at there);
  is "it comes back when the place is free" "[pet]" (installed ());
  nothing_left "and nothing waits any more";

  (* What isn't the app stays, and what a link leads to. *)
  Files.make_folder (at (apps_there @ [ "notes" ]));
  Files.write (at (apps_there @ [ "notes"; "notes.txt" ])) "mine";
  is "a folder that isn't the app" "apps/notes on the device isn't the app notes" (Device.uninstall "notes");
  app "notes" "zig";
  is "and an install" "isn't the app notes" (Device.send_app ~serial ~apps:(at apps_there) "notes" [ (at [ "apps"; "pet"; "icon.txt" ], "app"); (at [ "apps"; "notes"; "app.conf" ], "app.conf") ] |> Result.map (fun _ -> ""));
  check "it is still there" (Files.read (at (apps_there @ [ "notes"; "notes.txt" ])) = "mine");
  Files.remove (at (apps_there @ [ "notes" ]));
  Files.make_folder (at [ "linked" ]);
  Files.write (at [ "linked"; "app.conf" ]) "name = pet\n";
  Files.write (at [ "linked"; "app" ]) "mine";
  let link () = Files.remove (at there); Unix.symlink (at [ "linked" ]) (at there) in
  link ();
  is "a link isn't an app, as on Home" "[]" (installed ());
  is "uninstall a link" "from the test copy. It was a link." (Device.uninstall "pet");
  check "the link is gone" (Files.kind (at there) = Files.Nothing);
  link ();
  is "install over a link" "It takes the place of a link." (install "pet");
  check "an app is there now" (Files.kind (at there) = Files.Folder && Files.read (at (there @ [ "app" ])) = "new\n");
  check "its folder stays" (Files.read (at [ "linked"; "app" ]) = "mine");
  Files.write (at (there @ [ "app" ])) "old";

  Files.write (at [ "running" ]) "";
  is "install again" "in the test copy. It is running: open any app and leave it" (install "pet");
  check "the new app replaces the old" (Files.read (at (there @ [ "app" ])) = "new\n");
  is "uninstall" "Uninstalled pet from the device" (Device.uninstall "pet");
  is "uninstall again" "error: pet isn't installed on the device." (Device.uninstall "pet");
  is "a path isn't a name" "error: ../bin isn't an app name." (Device.uninstall "../bin");
  is "none left" "[]" (installed ());

  (* Home has a place for 96. One with a name of Qubix OS, whether its program is there or not, and a damaged one take none. *)
  let put name =
    Files.make_folder (at (apps_there @ [ name ]));
    Files.write (at (apps_there @ [ name; "app.conf" ])) ("name = " ^ name ^ "\n");
    Files.write (at (apps_there @ [ name; "app" ])) "one";
    Unix.chmod (at (apps_there @ [ name; "app" ])) 0o755
  in
  List.iter put ([ "calculator"; "snake"; "system"; "pinyin"; "broken" ] @ List.init 95 (Printf.sprintf "app-%d"));
  Sys.remove (at (apps_there @ [ "broken"; "app" ]));
  is "the last place on Home" "Installed pet on the device" (install "pet");
  put "one-more";
  is "a newer version while Home is full" "Installed pet on the device" (install "pet");
  is "an uninstall while Home is full" "Uninstalled pet" (Device.uninstall "pet");
  Files.remove (at [ "built" ]);
  let full = "error: Home is full, so pet wasn't installed. It shows up to 96 installed apps. Take one away with ./qubix uninstall --device, and" in
  is "no place on Home" full (install "pet");
  check "nothing is built for a full Home" (not (Sys.file_exists (at [ "built" ])));
  is "Home got full during the build" full
    (Device.send_app ~serial ~apps:(at apps_there) "pet" [ (at [ "apps"; "pet"; "icon.txt" ], "app"); (at [ "apps"; "pet"; "app.conf" ], "app.conf") ] |> Result.map (fun _ -> ""));
  check "it isn't there" (Files.kind (at there) = Files.Nothing);
  nothing_left "nothing is left of what found no place";
  List.iter (fun name -> Files.remove (at (apps_there @ [ name ]))) (names apps_there);

  (* Another device takes the place of the only one during a build. It gets nothing, and the command says so. *)
  let gone = "error: The device one isn't on ADB any more, so the command stopped there. Nothing went to another device." in
  let called () = List.sort_uniq compare (List.map (fun line -> List.hd (String.split_on_char ' ' line)) (String.split_on_char '\n' (String.trim (Files.read (at [ "called" ]))))) in
  let swapped label act =
    devices "one\tdevice\n";
    Files.write (at [ "swap" ]) "two\tdevice\n";
    Files.write (at [ "called" ]) "";
    is label gone (act ());
    check (label ^ ": it was swapped") (Files.read (at [ "devices" ]) = "two\tdevice\n");
    check (label ^ ": the other one gets nothing") (called () = [ "one" ])
  in
  swapped "a swap" (fun () -> install "pet");
  swapped "a swap during a push" (fun () -> Device.push ~root:fake ~cwd:fake None);
  Unix.putenv "ANDROID_SERIAL" "one";
  swapped "a swap of a chosen device" (fun () -> install "pet");
  Unix.putenv "ANDROID_SERIAL" "";
  is "a package after a swap" gone (Device.install_package ~serial "nothing.deb");
  devices "one\tdevice\n";
  Files.write (at [ "leaves" ]) "";
  is "a cable that is pulled while a file goes" gone (install "pet");
  devices "one\toffline\n";
  is "a device that doesn't answer" gone (Device.on_device ~serial [ "where" ]);
  (* With several devices every command stays with the one that was chosen. *)
  devices "two\tdevice\none\tdevice\n";
  Unix.putenv "ANDROID_SERIAL" "one";
  Files.write (at [ "called" ]) "";
  let picture = at [ "picture.png" ] in
  is "a chosen device gets the app" "Installed pet on the device" (install "pet");
  is "it lists its apps" "[pet]" (installed ());
  is "it loses the app" "Uninstalled pet" (Device.uninstall "pet");
  is "its screenshot" picture (Device.screenshot (Some picture));
  is "its keys" "Qubix isn't running on the device" (Device.key [ "a" ] |> Result.map (fun () -> ""));
  is "its log, which isn't there" "error: " (Device.log ());
  check "no other one is asked" (called () = [ "one" ]);
  Unix.putenv "ANDROID_SERIAL" "";
  devices "one\tdevice\n";

  (* With the package installed, the test copy gets the apps only while it runs. *)
  Files.make_folder (at [ "package" ]);
  List.iter
    (fun name ->
      Files.write (at [ "package"; name ]) "";
      Unix.chmod (at [ "package"; name ]) 0o755)
    [ "qubix-system"; "qubix-calculator" ];
  let own = [ "user"; ".local"; "share"; "qubix"; "apps"; "pet"; "app" ] in
  is "beside a test copy that runs" "open any app and leave it" (install "pet");
  check "it goes to the test copy" (Sys.file_exists (at (there @ [ "app" ])) && not (Sys.file_exists (at own)));
  Files.write (at [ "ends" ]) "";
  is "a test copy that ends during the build" "error: The device would put pet into another Qubix OS now" (install "pet");
  check "nothing goes to the installed one" (not (Sys.file_exists (at own)));
  is "with the package" "in the installed Qubix OS. Home shows it after the built-in pages when Qubix OS starts: choose the Qubix tile" (install "pet");
  check "it goes to the installed one" (Files.read (at own) = "new\n");
  Files.remove (at there);
  check "a push takes it along" (Device.send_app ~test_copy:true ~serial ~apps:(at apps_there) "pet" [ (at [ "apps"; "pet"; "app.conf" ], "app"); (at [ "apps"; "pet"; "app.conf" ], "app.conf") ] = Ok { Device.target = Test_copy; running = false; over_link = false });
  check "to the test copy" (Sys.file_exists (at (there @ [ "app" ])));
  Files.write (at [ "installed-running" ]) "";
  is "while the installed one runs" "open any app and leave it" (install "pet");
  is "its log" "the log of the installed one" (Device.log ());
  check "its folder" (Device.apps () = Ok (Device.Installed, at [ "user"; ".local"; "share"; "qubix"; "apps" ], [ "pet" ]));
  is "a built-in app of the package" "calculator comes with Qubix OS" (install "calculator");
  (* A push without Rust takes its apps out of the test copy, and nothing else. *)
  let bin = [ "user"; "qubix-dev"; "bin" ] and built = [ "zig-out"; "device"; "bin" ] in
  Files.make_folder (at [ "system" ]);
  Files.write (at [ "system"; "apps.zig" ]) "    .{ .kind = .tools, .icon = .files, .name = \"calculator\" },\n    .{ .kind = .games, .icon = .files, .name = \"snake\" },\n";
  Files.make_folder (at built);
  List.iter (fun name -> Files.write (at (built @ [ name ])) "new") [ "qubix-system"; "qubix-pinyin"; "qubix-calculator" ];
  List.iter (fun name -> Files.write (at (bin @ [ name ])) "old") [ "qubix-snake"; "mine" ];
  is "a push" "A test copy of Qubix OS runs on the device" (Device.push ~root:fake ~cwd:fake None);
  check "an app that the build left out goes" (names bin = [ "mine"; "qubix-calculator"; "qubix-pinyin"; "qubix-system" ]);
  check "the others are new" (Files.read (at (bin @ [ "qubix-calculator" ])) = "new");
  check "an installed app stays" (Sys.file_exists (at (there @ [ "app" ])));

  (* A built-in app is sent with the others, by its name or its folder. So it needs no place on Home, and never gets there twice. *)
  let line name = Printf.sprintf "    .{ .kind = .demos, .icon = .files, .name = \"%s\" },\n" name in
  Files.write (at [ "system"; "apps.zig" ]) (String.concat "" (List.map line [ "calculator"; "snake"; "catalogue"; "go"; "ocaml"; "rust" ]));
  app "snake" "rust";
  Files.make_folder (at [ "templates"; "zig" ]);
  Files.write (at [ "templates"; "zig"; "app.conf" ]) "name = catalogue\nlanguage = zig\n";
  (* These have a program, and no folder of their name in apps/. *)
  let without_folder = [ "catalogue"; "go"; "ocaml"; "rust" ] in
  List.iter (fun name -> Files.write (at (built @ [ "qubix-" ^ name ])) "new") without_folder;
  let push_it argument = Device.push ~root:fake ~cwd:fake (Some argument) in
  let nothing_happens label expected act =
    let user = tree (at [ "user" ]) in
    List.iter (fun name -> Files.remove (at [ name ])) [ "called"; "started" ];
    is label expected (act ());
    let called = if Sys.file_exists (at [ "called" ]) then Files.read (at [ "called" ]) else "" in
    check (label ^ ": the test copy runs on, and nothing is sent")
      (Sys.file_exists (at [ "running" ]) && tree (at [ "user" ]) = user && not (Str_find.contains called " push" || Sys.file_exists (at [ "started" ])))
  in
  let built_ins label =
    let before = tree (at apps_there) in
    List.iter
      (fun (argument, name) ->
        Files.remove (at [ "built" ]);
        is (label ^ ", push " ^ argument) "A test copy of Qubix OS runs on the device" (push_it argument);
        check (label ^ ": it opens " ^ name) (String.ends_with ~suffix:("device.sh run " ^ name ^ "\n") (Files.read (at [ "started" ])));
        check (label ^ ": only Qubix OS is built for " ^ name) (List.length (String.split_on_char '\n' (String.trim (Files.read (at [ "built" ])))) = 1);
        check (label ^ ": Home has no second " ^ name) (tree (at apps_there) = before))
      ([ ("calculator", "calculator"); ("apps/calculator", "calculator"); ("./apps/calculator/", "calculator"); ("templates/zig", "catalogue") ]
      @ List.map (fun name -> (name, name)) without_folder);
    (* This build has no Snake, and neither has the test copy. *)
    List.iter
      (fun argument ->
        nothing_happens (label ^ ", push " ^ argument) "error: This build has no snake, so nothing was sent." (fun () -> push_it argument);
        nothing_happens (label ^ ", install " ^ argument) "error: snake comes with Qubix OS, so it isn't installed on its own." (fun () -> install argument))
      [ "snake"; "apps/snake" ];
    let go = at (built @ [ "qubix-go" ]) in
    Unix.rename go (at [ "go" ]);
    nothing_happens (label ^ ", push go without its program") "error: This build has no go, so nothing was sent." (fun () -> push_it "go");
    Unix.rename (at [ "go" ]) go;
    Files.remove (at [ "built" ]);
    (* A folder of such a name is somebody's own app. It is refused, and never passed over for the built-in one. *)
    List.iter
      (fun name ->
        app name "zig";
        let taken = "error: app.conf: Qubix OS uses the name " ^ name ^ " itself" in
        List.iter
          (fun argument ->
            nothing_happens (label ^ ", push one's own " ^ argument) taken (fun () -> push_it argument);
            nothing_happens (label ^ ", install one's own " ^ argument) taken (fun () -> install argument);
            nothing_happens (label ^ ", run one's own " ^ argument) taken (fun () -> Commands.run ~root:fake ~cwd:fake argument |> Result.map (fun _ -> "")))
          [ name; "apps/" ^ name ];
        Files.remove (at [ "apps"; name ]))
      without_folder;
    List.iter
      (fun name ->
        nothing_happens (label ^ ", push " ^ name) "error: There is no app in " (fun () -> push_it name);
        nothing_happens (label ^ ", install " ^ name) "error: There is no app in " (fun () -> install name);
        app name "zig";
        nothing_happens (label ^ ", push an app named " ^ name) ("error: app.conf: Qubix OS uses the name " ^ name ^ " itself") (fun () -> push_it name);
        Files.remove (at [ "apps"; name ]))
      [ "system"; "pinyin" ];
    check (label ^ ": nothing is built for them") (not (Sys.file_exists (at [ "built" ])))
  in
  let kept = tree (at apps_there) in
  Unix.rename (at apps_there) (at [ "kept" ]);
  Files.make_folder (at apps_there);
  built_ins "no installed app";
  List.iter put (List.init 96 (Printf.sprintf "app-%d"));
  built_ins "a full Home";
  put "snake";
  is "an older copy goes" "Uninstalled snake from the device" (Device.uninstall "snake");
  Files.remove (at apps_there);
  Unix.rename (at [ "kept" ]) (at apps_there);
  check "the apps are as before" (tree (at apps_there) = kept);
  List.iter (fun name -> Sys.remove (at (built @ [ "qubix-" ^ name ]))) without_folder;
  is "a push without those" "A test copy of Qubix OS runs on the device" (Device.push ~root:fake ~cwd:fake None);

  (* A push over a test copy that runs. Nothing changes on the device before that one has ended, or if it doesn't end. *)
  let running () = Sys.file_exists (at [ "running" ]) in
  let script_there = [ "user"; "qubix-dev"; "device.sh" ] in
  let push app = Files.write (at [ "early" ]) ""; Device.push ~root:fake ~cwd:fake app in
  Files.write (at script_there) "its script";
  Files.write (at (bin @ [ "qubix-snake" ])) "old";
  Files.write (at (bin @ [ "qubix-calculator" ])) "old";
  Files.write (at (there @ [ "app" ])) "old";
  Files.write (at [ "stubborn" ]) "";
  List.iter
    (fun app ->
      is "a test copy that doesn't end" "error: The test copy from before still runs after 20 seconds and keeps the screen, so nothing was sent." (push app);
      check "it is as it was"
        (running () && Files.read (at [ "early" ]) = ""
        && List.map (fun path -> Files.read (at path)) [ script_there; bin @ [ "qubix-snake" ]; bin @ [ "qubix-calculator" ]; there @ [ "app" ] ] = [ "its script"; "old"; "old"; "old" ]))
    [ None; Some "pet"; Some "calculator" ];
  Sys.remove (at [ "stubborn" ]);
  Files.write (at [ "breaks" ]) "";
  is "a transfer that breaks" "error: adb push --sync" (push None);
  check "no test copy runs with a part of it" ((not (running ())) && Files.read (at [ "early" ]) = "");
  Sys.remove (at [ "breaks" ]);
  is "the next push" "A test copy of Qubix OS runs on the device" (push None);
  is "a push with an app" "A test copy of Qubix OS runs on the device" (push (Some "pet"));
  check "the one from before had ended" (Files.read (at [ "early" ]) = "");
  nobody_knows ();
  check "everything is new" (names bin = [ "mine"; "qubix-calculator"; "qubix-pinyin"; "qubix-system" ] && Files.read (at (bin @ [ "qubix-calculator" ])) = "new" && Files.read (at (there @ [ "app" ])) = "new\n");
  is "it ends" "Stopped Qubix. The launcher from before comes back." (Device.stop ());
  is "and only once" "Qubix isn't running." (Device.stop ());
  nobody_knows ();
  let deb = at [ Printf.sprintf "qubix-test-%d.deb" (Unix.getpid ()) ] in
  Files.write deb "package";
  is "a package" "when it starts next.\nRestart the device once, so that it works." (Device.install_package ~serial deb);
  check "what was half done is finished first, and a failure there stops nothing" (Sys.file_exists (at [ "configured" ]));
  check "also of the same version" (Str_find.contains (Files.read (at [ "apt" ])) "--reinstall");
  check "exactly that file, and nothing of the script" (Files.read (at [ "unpacked" ]) = "package");
  Files.write (at [ "needs" ]) "hello librime";
  Files.write (at [ "hook" ]) "";
  Sys.remove (at [ "unpacked" ]);
  is "what it needs can't be installed" "E: hook" (Device.install_package ~serial deb);
  check "then it isn't unpacked" (not (Sys.file_exists (at [ "unpacked" ])));
  Sys.remove (at [ "hook" ]);
  is "a package that needs more" "when it starts next." (Device.install_package ~serial deb);
  check "apt installs only that" (Str_find.contains (Files.read (at [ "apt" ])) "--mark-auto --no-remove -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold hello librime\n" && Files.read (at [ "unpacked" ]) = "package");
  check "its copy on the device is gone" (not (Array.exists (fun name -> String.starts_with ~prefix:"qubix-package." name && Sys.file_exists ("/var/tmp/" ^ name ^ "/" ^ Filename.basename deb)) (Sys.readdir "/var/tmp")));
  Files.write (at [ "refuse" ]) "";
  is "a package that apt refuses" "E: held" (Device.install_package ~serial deb);
  Files.remove (at [ "user"; "qubix-dev" ]);
  is "without any push" "Installed pet on the device" (install "pet");
  check "no folder of a push is left" (not (Sys.file_exists (at [ "user"; "qubix-dev" ])));
  is "uninstall from the installed one" "Uninstalled pet from the device, from the installed Qubix OS." (Device.uninstall "pet");
  check "it is gone there" (not (Sys.file_exists (at own)));

  Unix.putenv "PATH" path;
  Files.remove fake

(* The apps folder of the emulator: only an app of the right name is replaced or removed, a link is never followed, and
   the last version stays when something fails. *)
let emulator_apps () =
  let base = Filename.concat (Unix.realpath (Filename.get_temp_dir_name ())) (Printf.sprintf "qubix-apps-%d" (Unix.getpid ())) in
  let apps = Filename.concat base "apps" in
  let at = List.fold_left Filename.concat base in
  (* Relative to the folder of the user, also after the command has gone to another one. An empty value is none. *)
  let homes = Sys.getenv_opt "QUBIX_HOME" in
  Unix.putenv "QUBIX_APPS" "try/apps";
  Unix.putenv "QUBIX_HOME" "../try";
  Installed.anchor ~cwd:base;
  check "a relative apps folder" (Installed.folder () = at [ "try/apps" ]);
  check "the same one for the emulator" (Sys.getenv "QUBIX_APPS" = Installed.folder () && Sys.getenv "QUBIX_HOME" = at [ "../try" ]);
  Installed.anchor ~cwd:"/elsewhere";
  check "a whole path stays" (Installed.folder () = at [ "try/apps" ]);
  Unix.putenv "QUBIX_APPS" "";
  Unix.putenv "QUBIX_HOME" "";
  Installed.anchor ~cwd:base;
  check "an empty one is the usual folder" (Installed.folder () = List.fold_left Filename.concat (Sys.getenv "HOME") [ ".local"; "share"; "qubix"; "apps" ]);
  check "and stays empty" (Sys.getenv "QUBIX_APPS" = "" && Sys.getenv "QUBIX_HOME" = "");
  (* Without a home folder nothing lands in the folder where the command runs. *)
  let home = Sys.getenv_opt "HOME" and profile = Sys.getenv_opt "USERPROFILE" in
  Unix.putenv "USERPROFILE" "";
  List.iter
    (fun none ->
      Unix.putenv "HOME" none;
      let refuses label act =
        check (Printf.sprintf "%s with HOME=%s" label none)
          (match act () with _ -> false | exception Failure text -> String.starts_with ~prefix:"There is no folder for installed apps, " text)
      in
      refuses "apps" (fun () -> ignore (Installed.apps ()));
      refuses "install" (fun () -> ignore (Installed.replace "pet" (fun _ -> failwith "it went on")));
      refuses "uninstall" (fun () -> ignore (Installed.remove "pet"));
      Unix.putenv "QUBIX_APPS" "try/apps";
      check "a folder that is named still counts" (Installed.folder () = "try/apps");
      Unix.putenv "QUBIX_APPS" "")
    [ ""; "ada" ];
  Unix.putenv "USERPROFILE" (Option.value profile ~default:"");
  Unix.putenv "HOME" (Option.value home ~default:"");
  Unix.putenv "QUBIX_HOME" (Option.value homes ~default:"");
  Unix.putenv "QUBIX_APPS" apps;
  let is label expected result =
    let text = match result with Ok text -> text | Error text -> "error: " ^ text in
    check (Printf.sprintf "%s: %S" label text) (Str_find.contains text expected)
  in
  check "no apps folder" (Installed.apps () = (apps, []));
  is "nothing to uninstall" "error: pet isn't installed." (Installed.remove "pet");
  check "and nothing is made" (Files.kind base = Files.Nothing);
  let put path text =
    Files.make_folder (Filename.dirname (at path));
    Files.write (at path) text
  in
  let version name text into =
    Files.write (Filename.concat into Installed.program) text;
    Unix.chmod (Filename.concat into Installed.program) 0o755;
    Files.write (Filename.concat into "app.conf") ("name = " ^ name ^ "\n")
  in
  let install ?rename name text = Installed.replace ?rename name (version name text) in
  let program name = Files.read (at [ "apps"; name; Installed.program ]) in
  is "install" "" (install "tree" "one");
  is "install another" "" (install "pet" "one");
  put [ "apps"; "half"; "app.conf" ] "name = half\n";
  check "apps by name" (Installed.apps () = (apps, [ "pet"; "tree" ]));
  is "a new version" "" (install "pet" "two");
  check "it is there" (program "pet" = "two");
  let left () = List.sort compare (Array.to_list (Sys.readdir (at [ ".qubix-install" ]))) in
  check "nothing is left beside it" (left () = [ "lock" ]);

  (* A version that can't be made or moved in leaves the last one. *)
  is "a version that fails" "The version from before is still there."
    (Installed.replace "pet" (fun into ->
         version "pet" "three" into;
         ignore (Files.read (at [ "nothing" ]))));
  check "the last one stays" (program "pet" = "two" && left () = [ "lock" ]);
  let failing at_call =
    let calls = ref 0 in
    fun from into ->
      incr calls;
      if !calls = at_call then raise (Unix.Unix_error (Unix.ENOSPC, "rename", from)) else Unix.rename from into
  in
  List.iter
    (fun call ->
      is "a move that fails" "The version from before is still there." (install ~rename:(failing call) "pet" "three");
      check "the last one comes back" (program "pet" = "two" && left () = [ "lock" ]))
    [ 1; 2 ];
  is "a first version that fails" "Nothing has changed." (install ~rename:(failing 1) "new-one" "one");
  check "nothing is there" (Files.kind (at [ "apps"; "new-one" ]) = Files.Nothing);

  (* The computer went off after the old version moved out. *)
  let interrupted () =
    put [ ".qubix-install"; "for-pet" ] "apps";
    Unix.rename (at [ "apps"; "pet" ]) (at [ ".qubix-install"; "old-pet" ])
  in
  interrupted ();
  put [ ".qubix-install"; "new-pet"; Installed.program ] "half";
  put [ ".qubix-install"; "gone-tree"; "app.conf" ] "name = tree\n";
  check "it comes back with the next command" (Installed.apps () = (apps, [ "pet"; "tree" ]) && program "pet" = "two" && left () = [ "lock" ]);

  (* Another apps folder beside this one takes nothing that isn't its own, and loses nothing for it either. *)
  interrupted ();
  let waits label = check label (Files.read (at [ ".qubix-install"; "old-pet"; Installed.program ]) = "two" && left () = [ "for-pet"; "lock"; "old-pet" ]) in
  Unix.putenv "QUBIX_APPS" (at [ "apps-try" ]);
  check "another folder stays empty" (Installed.apps () = (at [ "apps-try" ], []));
  waits "the version waits";
  is "a first version there" "" (install "pet" "other");
  waits "it still waits";
  check "both are there" (Files.read (at [ "apps-try"; "pet"; Installed.program ]) = "other");
  is "a second one has no place for the first" "QUBIX_APPS=" (install "pet" "another");
  check "the first one stays" (Files.read (at [ "apps-try"; "pet"; Installed.program ]) = "other");
  is "uninstall there" "Uninstalled pet." (Installed.remove "pet");
  waits "it waits after all this";
  Unix.putenv "QUBIX_APPS" apps;

  (* Something else is at its place, then the app itself. *)
  put [ "apps"; "pet"; "notes.txt" ] "mine";
  ignore (Installed.apps ());
  waits "it waits while a folder has its place";
  check "the folder stays" (Files.read (at [ "apps"; "pet"; "notes.txt" ]) = "mine");
  Files.remove (at [ "apps"; "pet" ]);
  check "it comes back to its own folder" (Installed.apps () = (apps, [ "pet"; "tree" ]) && program "pet" = "two" && left () = [ "lock" ]);
  put [ ".qubix-install"; "for-pet" ] "apps";
  put [ ".qubix-install"; "old-pet"; Installed.program ] "one";
  check "one that was replaced goes" (Installed.apps () = (apps, [ "pet"; "tree" ]) && program "pet" = "two" && left () = [ "lock" ]);

  (* A damaged version, which has the name of the app but can't be started, never costs the one that waits. *)
  let without_program into = Files.remove (Filename.concat into Installed.program) in
  let damages =
    [
      ("no program", without_program); ("a folder in its place", fun into -> without_program into; Files.make_folder (Filename.concat into Installed.program));
      ("an empty program", fun into -> Files.write (Filename.concat into Installed.program) "");
      ("a long app.conf", fun into -> Files.write (Filename.concat into "app.conf") ("name = pet\n#" ^ String.make 2048 'x'));
    ]
    @ if Sys.win32 then [] else
      [
        ("a link in its place", fun into -> without_program into; Unix.symlink (at [ "apps"; "tree"; Installed.program ]) (Filename.concat into Installed.program));
        ("a pipe in its place", fun into -> without_program into; Unix.mkfifo (Filename.concat into Installed.program) 0o755);
        ("a program that may not run", fun into -> Unix.chmod (Filename.concat into Installed.program) 0o644);
      ]
  in
  List.iter
    (fun (what, damage) ->
      let damaged_beside () =
        interrupted ();
        Files.make_folder (at [ "apps"; "pet" ]);
        version "pet" "damaged" (at [ "apps"; "pet" ]);
        damage (at [ "apps"; "pet" ])
      in
      damaged_beside ();
      check (what ^ ": it isn't listed") (Installed.apps () = (apps, [ "tree" ]));
      waits (what ^ ": the version from before waits");
      is what "It was damaged. The version from before is there now." (Installed.remove "pet");
      check (what ^ ": it is back") (Installed.apps () = (apps, [ "pet"; "tree" ]) && program "pet" = "two" && left () = [ "lock" ]);
      damaged_beside ();
      List.iter
        (fun call ->
          is what "The version from before is still there." (install ~rename:(failing call) "pet" "three");
          waits (what ^ ": it waits after an install that fails"))
        [ 1; 2 ];
      is (what ^ ": installing repairs it") "" (install "pet" "two");
      check (what ^ ": and one is left") (Installed.apps () = (apps, [ "pet"; "tree" ]) && program "pet" = "two" && left () = [ "lock" ]);
      (* The new one has the same defect, or the one that is there has it and nothing waits. *)
      is what "couldn't be installed: the new version isn't complete." (Installed.replace "pet" (fun into -> version "pet" "three" into; damage into));
      check (what ^ ": the last one stays") (program "pet" = "two" && left () = [ "lock" ]);
      damage (at [ "apps"; "pet" ]);
      is what "Uninstalled pet." (Installed.remove "pet");
      is what "" (install "pet" "two"))
    damages;
  is "a place that was taken meanwhile" "something else is at " (Installed.replace "late" (fun into -> version "late" "one" into; put [ "apps"; "late"; "notes.txt" ] "mine"));
  check "what came stays" (Files.read (at [ "apps"; "late"; "notes.txt" ]) = "mine" && left () = [ "lock" ]);
  Files.remove (at [ "apps"; "late" ]);

  (* A version without a note, from an older command: nobody knows its folder. *)
  Unix.rename (at [ "apps"; "pet" ]) (at [ ".qubix-install"; "old-pet" ]);
  check "it isn't guessed" (Installed.apps () = (apps, [ "tree" ]) && left () = [ "lock"; "old-pet" ]);
  is "the app may be installed anew" "" (install "pet" "two");
  is "but not a version after it" "an older version of it still waits in" (install "pet" "three");
  check "nothing has changed" (program "pet" = "two" && left () = [ "lock"; "old-pet" ]);
  Files.remove (at [ ".qubix-install"; "old-pet" ]);

  (* What isn't the app stays, and what a link leads to. *)
  put [ "work"; "notes.txt" ] "mine";
  put [ "apps"; "notes"; "notes.txt" ] "mine";
  is "a folder without app.conf" "It has no app.conf. Move it" (Installed.remove "notes");
  is "a folder in the way" "nothing has changed. It has no app.conf." (install "notes" "one");
  put [ "apps"; "other"; "app.conf" ] "name = tree\n";
  is "a folder of another app" "Its app.conf names tree." (Installed.remove "other");
  put [ "apps"; "file" ] "mine";
  is "a file" "It is a file." (install "file" "one");
  check "they are all there" (List.for_all (fun path -> Files.read (at path) = "mine") [ [ "apps"; "notes"; "notes.txt" ]; [ "apps"; "file" ] ]);
  if not Sys.win32 then begin
    Files.make_folder (at [ "apps"; "pipe" ]);
    Unix.mkfifo (at [ "apps"; "pipe"; "app.conf" ]) 0o644;
    check "a pipe holds no list up" (not (List.mem "pipe" (snd (Installed.apps ()))));
    is "a folder with a pipe" "It has no app.conf." (Installed.remove "pipe");
    Files.remove (at [ "apps"; "pipe" ]);
    Unix.mkfifo (at [ "apps"; "pipe" ]) 0o644;
    is "a pipe itself" "It isn't a folder." (install "pipe" "one");
    Files.remove (at [ "apps"; "pipe" ]);
    put [ "work"; "app.conf" ] "name = linked\n";
    let link () = Unix.symlink (at [ "work" ]) (at [ "apps"; "linked" ]) in
    let work_stays label = check label (Files.read (at [ "work"; "notes.txt" ]) = "mine" && Sys.file_exists (at [ "work"; "app.conf" ])) in
    link ();
    check "a link isn't an app, as on Home" (not (List.mem "linked" (snd (Installed.apps ()))));
    is "uninstall a link" "which was a link. The folder that it led to, " (Installed.remove "linked");
    check "the link is gone" (Files.kind (at [ "apps"; "linked" ]) = Files.Nothing);
    work_stays "its folder stays";
    link ();
    is "install over a link" "It takes the place of a link." (install "linked" "one");
    check "an app is there now" (Files.kind (at [ "apps"; "linked" ]) = Files.Folder && program "linked" = "one");
    work_stays "its folder stays after an install";
    Unix.symlink (at [ "work" ]) (at [ "apps"; "pet"; "work" ]);
    is "uninstall with a link inside" "Uninstalled pet." (Installed.remove "pet");
    work_stays "the folder of a link inside stays";
    Unix.symlink (at [ "nowhere" ]) (at [ "apps"; "lost" ]);
    is "a link to nothing" "Uninstalled lost" (Installed.remove "lost")
  end;
  (* Home has a place for 96. One with a name of Qubix OS, a damaged one and a link take none. *)
  Files.remove (at [ "apps" ]);
  let of_system = App.names_of_system ~root:(repository ()) in
  let add name = Installed.replace ~of_system name (version name "one") in
  let count () = List.length (snd (Installed.apps ())) in
  List.iter (fun name -> is "a name of Qubix OS from before" "" (install name "one")) [ "snake"; "system"; "pinyin" ];
  put [ "apps"; "broken"; "app.conf" ] "name = broken\n";
  if not Sys.win32 then Unix.symlink (at [ "work" ]) (at [ "apps"; "linked" ]);
  for number = 1 to 96 do
    is (Printf.sprintf "app %d" number) "" (add (Printf.sprintf "app-%d" number));
    if List.mem number [ 64; 65; 96 ] then check (Printf.sprintf "%d apps are there" number) (count () = number + 3)
  done;
  let full name = Printf.sprintf "error: Home is full, so %s wasn't installed. It shows up to 96 installed apps. Take one away with ./qubix uninstall, and" name in
  is "no place on Home" (full "gps-notes") (add "gps-notes");
  is "nor for a repaired one" (full "broken") (add "broken");
  if not Sys.win32 then is "nor in place of a link" (full "linked") (add "linked");
  check "nothing has changed" (count () = 99 && Files.kind (at [ "apps"; "gps-notes" ]) = Files.Nothing && left () = [ "lock" ]);
  is "a newer version" "" (Installed.replace ~of_system "app-7" (version "app-7" "two"));
  check "it is there" (program "app-7" = "two");
  (* Without a program to build it: that this is the answer shows that it comes before the build. *)
  put [ "work"; "gps-notes"; "app.conf" ] "name = gps-notes\nlanguage = zig\n";
  is "before the build" (full "gps-notes") (Commands.install ~root:(repository ()) ~cwd:base "work/gps-notes" |> Result.map (fun _ -> ""));
  is "uninstall one" "Uninstalled app-7." (Installed.remove "app-7");
  is "now there is a place" "" (add "gps-notes");
  List.iter (fun name -> is "uninstall the one from before" ("Uninstalled " ^ name ^ ".") (Installed.remove name)) [ "snake"; "system"; "pinyin" ];
  is "uninstall an unknown one" "error: gone isn't installed." (Installed.remove "gone");
  is "a path isn't a name" "error: ../work isn't an app name." (Installed.remove "../work");
  if not Sys.win32 then begin
    Files.remove (at [ ".qubix-install" ]);
    Unix.symlink (at [ "work" ]) (at [ ".qubix-install" ]);
    put [ "work"; "gone-fishing" ] "mine";
    is "a link in place of the folder for the work" ".qubix-install is no folder." (install "tree" "two");
    check "what it leads to stays" (Files.read (at [ "work"; "gone-fishing" ]) = "mine")
  end;
  Files.remove base

(* What ./qubix check finds in an app, and the package it makes. *)
let shelf () =
  check "sha256 of nothing" (Archive.sha256 "" = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
  check "sha256" (Archive.sha256 "abc" = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  check "sha256 over two blocks" (Archive.sha256 (String.make 1000 'a') = "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3");
  let root = repository () in
  (* A package and an index of the Store's own sample, made by another program. *)
  let sample = Filename.concat root "apps/store/sample/store" in
  let packed = Files.read (Filename.concat sample "packages/field-notes-1.0.0.tar") in
  let index = Files.read (Filename.concat sample "index") in
  check "the sample's checksum" (Str_find.contains index (Archive.sha256 packed));
  let icon = Files.read (Filename.concat root "kit/assets/icons/files.txt") in
  check "the sample's icon" (Str_find.contains index (Shelf.icon_words (Option.get (Shelf.icon_rows icon))));
  let conf = String.sub packed 512 (int_of_string ("0o" ^ String.sub packed 124 11)) in
  let after = 512 + (((String.length conf + 511) / 512) * 512) in
  let icon_length = int_of_string ("0o" ^ String.sub packed (after + 124) 11) in
  let program_at = after + 512 + (((icon_length + 511) / 512) * 512) in
  let program = String.sub packed (program_at + 512) (int_of_string ("0o" ^ String.sub packed (program_at + 124) 11)) in
  let same = Archive.tar [ File ("app.conf", conf, 0o644); File ("icon.txt", String.sub packed (after + 512) icon_length, 0o644); File ("app", program, 0o755) ] in
  check "the same archive as the sample's" (same = packed);

  check "private" (List.for_all (fun line -> Shelf.private_in line <> None)
    (* In parts, so that this file has no such thing itself. *)
    [ "mail ada@mail" ^ ".test"; "host = 192.168" ^ ".1.20"; "\"10.0" ^ ".0.7:80\""; "/home" ^ "/someone/notes"; "at 100.100" ^ ".1.2" ]);
  check "not private" (List.for_all (fun line -> Shelf.private_in line = None)
    [ "ada@example.org"; "192.0.2.7"; "version 10.2.1"; "/home/ada/notes"; "@import(\"kit\")"; "a @ b" ]);

  (* An example that nobody changed, then the same with everything corrected. *)
  let folder = Filename.concat (Filename.get_temp_dir_name ()) (Printf.sprintf "qubix-shelf-%d" (Unix.getpid ())) in
  let app =
    match Commands.create ~root ~cwd:(Filename.get_temp_dir_name ()) ~language:"zig" ~catalogue:false ("./" ^ Filename.basename folder) with
    | Ok folder -> folder
    | Error message -> failwith message
  in
  let example = Some (Files.read (Filename.concat app "icon.txt")) in
  let built_in = App.names_of_system ~root in
  check "the apps of Qubix OS" (List.mem "calculator" built_in && List.mem "music" built_in);
  let look name = Shelf.look_through ~built_in ~example app { App.name; language = "zig"; icon = "icon.txt" } in
  let corrections name = List.length (List.filter Shelf.is_correct (look name)) in
  check "a new app has four things to correct" (corrections "pixel-pet" = 4);
  check "and its name" (corrections "calculator" = 5);
  let put name text = Files.write (Filename.concat app name) text in
  let conf = "name = pixel-pet\nlanguage = zig\nversion = 1.2.0\nsummary = A pet of 24 pixels.\nauthor = Ada\nlicence = MIT\n" in
  put "app.conf" conf;
  put "README.md" "# pixel-pet\n";
  put "LICENSE" "MIT\n";
  put "icon.txt" icon;
  check "nothing left" (List.for_all (function Shelf.Good _ -> true | _ -> false) (look "pixel-pet"));
  (* The Store leaves out an app with such a title or summary. Its test in apps/store/src/catalogue.zig has the same rule. *)
  let with_line line = String.concat "\n" (List.filter (fun old -> not (String.starts_with ~prefix:"summary" line && String.starts_with ~prefix:"summary" old)) (String.split_on_char '\n' conf)) ^ line ^ "\n" in
  List.iter
    (fun key ->
      List.iter
        (fun (what, text, expected) ->
          put "app.conf" (with_line (key ^ " = " ^ text));
          check (Printf.sprintf "a %s with %s" key what) (corrections "pixel-pet" = expected))
        [ ("a tab", "A\tpet", 1); ("a control character of two bytes", "A\xC2\x85pet", 1); ("the last control character", "A\x7Fpet", 1);
          ("half a character", "A pet \xE4\xBD", 1); ("half a character inside", "A \xE4\xBD pet", 1); ("Chinese", "像素宠物", 0); ("a hard space", "A\xC2\xA0pet", 0) ])
    [ "title"; "summary" ];
  put "app.conf" conf;
  (* The package has the icon as it is in the folder, and the kit takes no row with a space. *)
  let rows = String.split_on_char '\n' (String.trim icon) in
  let one_row change = String.concat "\n" (List.mapi (fun at row -> if at = 7 then change row else row) rows) ^ "\n" in
  let example_rows = String.split_on_char '\n' (String.trim (Option.get example)) in
  List.iter
    (fun (what, text, expected) ->
      put "icon.txt" text;
      check ("an icon with " ^ what) (corrections "pixel-pet" = expected))
    [ ("a space before a row", one_row (( ^ ) " "), 1); ("a space after a row", one_row (fun row -> row ^ " "), 1); ("a tab after a row", one_row (fun row -> row ^ "\t"), 1);
      ("a row of spaces", icon ^ "  \n", 1); ("the line ends of Windows", String.concat "\r\n" rows ^ "\r\n", 0); ("an empty line at the end", icon ^ "\n\n", 0);
      ("the pixels of the example", String.concat "\r\n" example_rows, 1) ];
  put "icon.txt" icon;
  (* Only LICENSE goes into the package. *)
  Sys.remove (Filename.concat app "LICENSE");
  let is_named name = List.exists (function Shelf.Correct text -> Str_find.contains text ("The licence is in " ^ name ^ ".") | _ -> false) (look "pixel-pet") in
  check "no licence" (corrections "pixel-pet" = 1);
  List.iter
    (fun name ->
      put name "MIT\n";
      check ("only " ^ name) (corrections "pixel-pet" = 1 && is_named name);
      Sys.remove (Filename.concat app name))
    [ "COPYING"; "LICENSE.md" ];
  Files.make_folder (Filename.concat app "LICENSES");
  check "a folder with a similar name" (corrections "pixel-pet" = 1 && not (is_named "LICENSES"));
  Files.make_folder (Filename.concat app "LICENSE");
  check "a folder with this name" (corrections "pixel-pet" = 1);
  Files.remove (Filename.concat app "LICENSE");
  put "LICENSE" "MIT\n";
  check "a licence again" (corrections "pixel-pet" = 0);
  put "app.conf" "name = pixel-pet\nlanguage = zig\nversion = new\nsummary = s\nauthor = Ada\nlicence = MIT\n";
  check "a bad version" (corrections "pixel-pet" = 1);
  put "src/key.txt" ("-----BEGIN PRIVATE" ^ " KEY-----");
  check "a key" (corrections "pixel-pet" = 2);

  let into = Filename.concat app "zig-out/store" in
  check "packed" (Result.is_ok (Shelf.pack ~into ~name:"pixel-pet" ~conf ~icon ~program:"\x7fELF" ~licences:(Shelf.licences ~root ~language:"cpp" ~name:"pixel-pet" "Mine.\n")));
  let index = Files.read (Filename.concat into "index") in
  List.iter
    (fun text -> check ("the index has " ^ text) (Str_find.contains index text))
    [ "qubix-store 1\n"; "app pixel-pet\ntitle = Pixel Pet\nversion = 1.2.0\n"; "code = PIXELPET\n"; "package = packages/pixel-pet-1.2.0.tar\n" ];
  let package = Files.read (Filename.concat into "packages/pixel-pet-1.2.0.tar") in
  List.iter
    (fun text -> check ("the package has " ^ text) (Str_find.contains package text))
    [ "LICENSES.txt"; "=== pixel-pet ===\n\nMine.\n"; "Reserved Font Name \"Monaspace\""; "Fusion Pixel Font"; "The Android Open Source Project";
      "Copyright (c) Zig contributors"; "musl as a whole is licensed" ];
  check "the package has the icon as it was" (Str_find.contains package (String.sub icon 0 (String.length icon)));
  check "it has no licence of another language" (not (Str_find.contains package "The Rust Project"));
  (* The Store shows the title of the index, and the device makes one itself, so both have to write a name in the same way. *)
  let shown name conf =
    ignore (Shelf.pack ~into ~name ~conf ~icon ~program:"\x7fELF" ~licences:"Mine.\n" |> Result.get_ok);
    let lines = String.split_on_char '\n' (Files.read (Filename.concat into "index")) in
    List.find_map (fun line -> if String.starts_with ~prefix:"title = " line then Some (String.sub line 8 (String.length line - 8)) else None) lines
  in
  List.iter
    (fun (name, title) -> check ("the title of " ^ name) (shown name conf = Some title))
    [ ("gps-notes", "GPS Notes"); ("my-nfc", "My NFC"); ("ssh-to-usb", "SSH To USB"); ("ocaml-lora-2", "OCaml LoRa 2"); ("gpsd", "Gpsd"); ("field-notes", "Field Notes") ];
  check "a title of its own" (shown "gps-notes" (conf ^ "title = Gps notes\n") = Some "Gps notes");
  let words = "const special = [_][]const u8{ " ^ String.concat ", " (List.map (Printf.sprintf "%S") Shelf.special_words) ^ " };" in
  check "the same special words in kit/app_title.zig" (Str_find.contains (Files.read (Filename.concat root "kit/app_title.zig")) words);
  Files.remove app

(* The saved browser pages have the licences of what is inside them, as readable text. *)
let browser_pages () =
  let read path = Files.read (Filename.concat (repository ()) path) in
  let escaped = Commands.replace_all [ ("&", "&amp;"); ("<", "&lt;"); (">", "&gt;"); ("\"", "&quot;"); ("'", "&#x27;") ] (Licences.text ~read [ "kit" ]) in
  List.iter
    (fun page ->
      let text = read page in
      match Str_find.index_from text 0 "<details id=\"licences\"" with
      | None -> check (page ^ " has the licences") false
      | Some start ->
          let part = String.sub text start (min (String.length text - start) (String.length escaped + 1000)) in
          check (page ^ " has all licences. zig build catalogue makes it again") (Str_find.contains part (String.trim escaped)))
    [ "docs/catalogue.html"; "docs/walkthrough.html" ]

(* The Debian package that ./qubix package makes, with a stand-in for the programs. *)
let debian () =
  let root = repository () in
  let read path = Files.read (Filename.concat root path) in
  check "the version" (Package.version_of (read "VERSION") |> Result.is_ok);
  check "a version" (Package.version_of "10.2.1\n" = Ok "10.2.1");
  List.iter (fun text -> check (Printf.sprintf "no version: %S" text) (Result.is_error (Package.version_of text))) [ ""; "0.1\n"; "0.1.\n"; "v0.1.0\n"; "0.1.0\n0.1.1\n" ];
  let files = Package.files ~read ~programs:[ ("qubix-system", "\x7fELF") ] in
  let there = List.map (fun (path, _, _) -> "/" ^ path) files in
  let text path = match List.find_opt (fun (name, _, _) -> name = path) files with Some (_, text, _) -> text | None -> "" in
  (* A path that is wrong in a service or the tile would show only on the device. *)
  List.iter
    (fun (file, path) ->
      check (file ^ " names " ^ path) (Str_find.contains (text file) path);
      check (path ^ " is in the package") (List.mem path there))
    [
      ("usr/lib/systemd/user/qubix.service", "/usr/lib/qubix/qubix-system");
      ("usr/lib/systemd/user/qubix-launcher.service", "/usr/bin/qubix");
      ("usr/lib/systemd/user/qubix-return.service", "/usr/bin/qubix");
      ("usr/lib/systemd/system/qubix-leaving@.service", "/usr/lib/qubix/qubix-system");
      ("usr/share/APPLaunch/applications/qubix.desktop", "/usr/bin/qubix");
      ("usr/bin/qubix", "/usr/lib/qubix/rime-ice");
      ("usr/bin/qubix", "/usr/lib/qubix/light-pin");
      ("usr/lib/systemd/system-shutdown/qubix-dark", "/usr/lib/qubix/light-pin");
      ("etc/apt/sources.list.d/qubix-os.sources", "/usr/share/keyrings/qubix-os-archive-keyring.gpg");
      ("usr/bin/qubix-update", "/usr/share/keyrings/qubix-os-archive-keyring.gpg");
      ("usr/bin/qubix-update", "/etc/apt/sources.list.d/qubix-os.sources");
      ("usr/bin/qubix-update", "/usr/lib/systemd/user/APPLaunch.service.d/50-qubix.conf");
    ];
  List.iter
    (fun name -> check (name ^ " can be started") (List.exists (fun (path, _, mode) -> path = "usr/bin/" ^ name && mode = 0o755) files))
    [ "qubix"; "qubix-update"; "qubix-backup" ];
  (* What gpg --dearmor makes of the same file. *)
  check "the key of the APT repository"
    (Archive.sha256 (text "usr/share/keyrings/qubix-os-archive-keyring.gpg") = "c13d8bd8fbe3602504244e40d36034c36744617227f87085a098eaab70493ec7");
  check "the picture of the tile" (String.starts_with ~prefix:"\x89PNG" (text "usr/share/APPLaunch/share/images/qubix.png"));
  check "the cube of the tile" (Package.cube_at 0. (-0.4) = Some (0xcf, 0xda, 0xe2) && Package.cube_at 0.9 0. = None);
  check "folders come before what is in them" (Package.folders_of [ "usr/lib/a"; "usr/b" ] = [ "usr"; "usr/lib" ]);
  List.iter
    (fun name ->
      let status = Sys.command (Filename.quote_command "sh" [ "-n"; Filename.concat root ("packaging/" ^ name) ]) in
      check (name ^ " is a shell script") (Sys.win32 || status = 0))
    [ "qubix"; "rime-ice"; "preinst"; "postinst"; "prerm"; "postrm"; "dark-when-off"; "light-pin" ];
  let programs = [ ("snake", "\x7fELF/home/ada/\000/home/ada/my qubix/kit/lib.rs"); ("music", "\x7fELF/home/ada/my qubi"); ("empty", "") ] in
  (match Package.folder_warning ~folder:"/home/ada/my qubix" programs with
  | Some text -> check "only the program with the path is named" (Str_find.contains text ": snake.\n")
  | None -> check "a program with the path of the folder is named" false);
  check "no program has the path" (Package.folder_warning ~folder:"/home/ada/other" programs = None);
  let package = Package.assemble ~version:"1.2.3" ~scripts:[ ("postinst", "#!/bin/sh\n") ] ~files ~compress:Result.ok |> Result.get_ok in
  check "a Debian package" (String.starts_with ~prefix:"!<arch>\ndebian-binary   " package);
  List.iter
    (fun text -> check ("the package has " ^ text) (Str_find.contains package text))
    [ "Package: qubix-os\nVersion: 1.2.3\nArchitecture: arm64\n"; "librime1t64 | librime1, rime-data-luna-pinyin, procps, ca-certificates, curl, gpgv, python3\nRecommends: "; "./usr/lib/systemd/user/default.target.wants/qubix.service"; "  usr/bin/qubix\n"; "./postinst"; "./conffiles"; "\000/etc/apt/sources.list.d/qubix-os.sources\n\000" ];
  check "dpkg looks after the checksum of a settings file itself" (not (Str_find.contains package "  etc/apt/sources.list.d/qubix-os.sources\n"))

(* A scratch folder with stand-ins for programs of the device, in front of the PATH. [act] gets the path of a file in it
   and a function that runs a script there, with its output and exit status. *)
let with_stand_ins name programs act =
  let base = Filename.concat (Unix.realpath (Filename.get_temp_dir_name ())) (Printf.sprintf "qubix-%s-%d" name (Unix.getpid ())) in
  let at = List.fold_left Filename.concat base in
  let put ?(mode = 0o644) path text =
    Files.make_folder (Filename.dirname (at path));
    Files.write (at path) text;
    Unix.chmod (at path) mode
  in
  List.iter (fun (name, text) -> put ~mode:0o755 [ "path"; name ] ("#!/bin/sh\n" ^ text ^ "\n")) programs;
  let path = Sys.getenv "PATH" in
  Unix.putenv "FAKE" base;
  Unix.putenv "PATH" (at [ "path" ] ^ ":/usr/bin:/bin:/usr/sbin:/sbin");
  let run script arguments =
    let status = Sys.command ("exec " ^ Filename.quote_command "sh" ~stdout:(at [ "said" ]) ~stderr:(at [ "said" ]) (script :: arguments)) in
    (Files.read (at [ "said" ]), status)
  in
  act ~at ~put ~run;
  Unix.putenv "PATH" path;
  Files.remove base

(* Makes named pipes to which nothing writes, and checks that [act] waits for none of them. If it does, each pipe is opened for a moment
   after ten seconds, so that the test fails and doesn't hang. *)
let with_pipes label pipes act =
  List.iter (fun pipe -> Files.remove pipe; Files.make_folder (Filename.dirname pipe); Unix.mkfifo pipe 0o600) pipes;
  let rescue = "sleep 10; for round in 1 2 3 4 5 6 7 8 9; do for pipe; do exec 3<>\"$pipe\"; sleep 0.1; exec 3>&-; done; done" in
  let null = Unix.openfile "/dev/null" [ O_RDWR ] 0 in
  let began = Unix.gettimeofday () in
  let id = Unix.create_process "/bin/sh" (Array.of_list ([ "sh"; "-c"; rescue; "sh" ] @ pipes)) null null null in
  Unix.close null;
  act ();
  check (label ^ ": nothing waits for a pipe") (Unix.gettimeofday () -. began < 10.);
  Unix.kill id Sys.sigkill;
  ignore (Unix.waitpid [] id)

(* Whose session the commands of the device are for, with a stand-in for /proc and /run/user. *)
let sessions () =
  let read path = Files.read (Filename.concat (repository ()) path) in
  let packaged = read "packaging/qubix" in
  let block text =
    match (Str_find.index_from text 0 "# The programs that draw on the display", Str_find.index_from text 0 "  echo \"$users\"\n}\n") with
    | Some start, Some stop -> String.sub text start (stop - start)
    | _ -> failwith "the script has no session_users"
  in
  check "both commands have one rule" (block packaged = block Device.script);
  (* The one of ./qubix stands deeper. *)
  let lights text =
    match (Str_find.index_from text 0 "set_light() {", Str_find.index_from text 0 "\"$light\" 50; fi") with
    | Some start, Some stop -> List.map String.trim (String.split_on_char '\n' (String.sub text start (stop - start)))
    | _ -> failwith "the script has no light_up"
  in
  check "and light the display alike" (lights packaged = lights Device.script);
  let programs =
    [
      ("id", {|if [ "$1" = -u ]; then echo 0; else echo "user-$2"; fi|});
      ("getent", {|echo "$2:x:1:1::/home/$2:/bin/sh"|});
      ("stat", {|cat "$3/uid"|});
      ("runuser", {|echo "$*"|});
    ]
  in
  with_stand_ins "sessions" programs (fun ~at ~put ~run ->
      put [ "qubix" ] (Commands.replace_all [ ("/proc/", at [ "proc" ] ^ "/"); ("/run/user", at [ "run" ]) ] packaged);
      Files.make_folder (at [ "run" ]);
      let program id uid file =
        put [ "proc"; id; "uid" ] (uid ^ "\n");
        Files.make_folder (at [ "proc"; id; "fd" ]);
        Unix.symlink file (at [ "proc"; id; "fd"; "5" ])
      in
      let is label expected status =
        let text, ended = run (at [ "qubix" ]) [ "launcher"; "status" ] in
        check (Printf.sprintf "%s: %S" label text) (Str_find.contains text expected && ended = status)
      in
      is "nobody" "Nobody is logged in" 1;
      program "50" "0" "/dev/fb0";
      Files.make_folder (at [ "run"; "0" ]);
      is "only services" "Nobody is logged in" 1;
      Files.make_folder (at [ "run"; "1001" ]);
      program "60" "1001" "/dev/null";
      is "the only session" "-u user-1001 -- env HOME=/home/user-1001" 0;
      Files.make_folder (at [ "run"; "1000" ]);
      is "two sessions" "More than one user has a session on this device: user-1000 user-1001." 1;
      program "70" "1001" "/dev/fb0";
      program "71" "1001" "/dev/fb_lcd";
      is "the one with the display" "-u user-1001" 0;
      program "80" "1000" "/dev/fb0";
      is "two with the display" "More than one user" 1)

(* What the rule for polkit allows is a promise of the install guide, so a new action needs a look at both. *)
let passwordless () =
  let rule = Files.read (Filename.concat (repository ()) "packaging/60-qubix.rules") in
  let actions = List.filter (String.starts_with ~prefix:"org.freedesktop.") (String.split_on_char '"' rule) in
  let network = List.map (( ^ ) "org.freedesktop.NetworkManager.") [ "network-control"; "enable-disable-wifi"; "wifi.scan"; "settings.modify.system" ] in
  check "the actions without a password"
    (actions = network @ [ "org.freedesktop.login1.power-off"; "org.freedesktop.login1.reboot"; "org.freedesktop.systemd1.manage-units"; "org.freedesktop.systemd1.manage-units" ]);
  check "the picture at the start may only be stopped"
    (Str_find.contains rule "action.lookup(\"unit\") == \"fb_load.service\" && action.lookup(\"verb\") == \"stop\"");
  check "besides it, only the count of the seconds may be started and stopped"
    (Str_find.contains rule {|/^qubix-leaving@(off|restart)-[a-z]+-[0-9]+\.service$/.test(action.lookup("unit")) && /^(start|stop)$/.test(action.lookup("verb"))|})

(* The pin of the display's light, with stand-ins for the programs of gpiod, and who sets it when Qubix OS starts. *)
let light_pin () =
  (* Each ends as its file says, and gpiodetect lists what it could read before. *)
  let programs =
    [ ("gpiodetect", {|cat "$FAKE/chips"; exit "$(cat "$FAKE/detects")"|}); ("gpioset", {|echo "$*" >> "$FAKE/set"; exit "$(cat "$FAKE/sets")"|}); ("id", "echo 1000") ]
  in
  with_stand_ins "pin" programs (fun ~at ~put ~run ->
      let packaging = Filename.concat (repository ()) "packaging" in
      let script = Filename.concat packaging "light-pin" in
      let was_set () = if Sys.file_exists (at [ "set" ]) then Files.read (at [ "set" ]) else "" in
      let tried ?(detects = 0) ?(sets = 0) arguments chips =
        put [ "chips" ] chips;
        put [ "set" ] "";
        put [ "detects" ] (string_of_int detects);
        put [ "sets" ] (string_of_int sets);
        let said, status = run script arguments in
        (was_set (), said, status)
      in
      let after arguments chips =
        let set, _, status = tried arguments chips in
        (set, status)
      in
      let chips = "gpiochip0 [pinctrl-bcm2835] (54 lines)\ngpiochip3 [m5ioe1] (14 lines)\n" in
      check "low" (after [ "low" ] chips = ("-t 0 -c gpiochip3 9=0\n", 0));
      check "high" (after [ "high" ] chips = ("-t 0 -c gpiochip3 9=1\n", 0));
      check "another device keeps its pins" (tried [ "low" ] "gpiochip0 [pinctrl-bcm2835] (54 lines)\n" = ("", "", 0));
      (* 127 is what the shell says of a program that isn't there. *)
      List.iter
        (fun detects ->
          let set, said, status = tried ~detects [ "low" ] "" in
          check (Printf.sprintf "a list that ends with %d is no device without the chip" detects)
            (set = "" && status = detects && Str_find.contains said "the pin of the light is not set"))
        [ 1; 127 ];
      check "another chip that can't be read is no reason to stop" (tried ~detects:1 [ "low" ] chips = ("-t 0 -c gpiochip3 9=0\n", "", 0));
      check "a pin that can't be set" (tried ~sets:1 [ "low" ] chips = ("-t 0 -c gpiochip3 9=0\n", "", 1));
      check "no level" (after [] chips = ("", 2));
      let put_pin ending = put ~mode:0o755 [ "pin" ] ("#!/bin/sh\necho \"$1\" >> \"$FAKE/set\"\nexit " ^ string_of_int ending ^ "\n") in
      put_pin 0;
      put [ "lights"; "backlight"; "max_brightness" ] "100\n";
      put [ "qubix" ] (Commands.replace_all [ ("/usr/lib/qubix/light-pin", at [ "pin" ]); ("/sys/class/backlight", at [ "lights" ]) ] (Files.read (Filename.concat packaging "qubix")));
      let home = Sys.getenv "HOME" in
      Unix.putenv "HOME" (at [ "home" ]);
      Unix.putenv "XDG_RUNTIME_DIR" (at [ "run" ]);
      Files.make_folder (at [ "run" ]);
      (* Whoever runs the tests may have moved the settings. An empty variable counts as none. *)
      let movers = [ "XDG_CONFIG_HOME"; "QUBIX_HOME"; "QUBIX_SETTINGS" ] in
      let moved = List.map (fun name -> (name, Option.value (Sys.getenv_opt name) ~default:"")) movers in
      List.iter (fun name -> Unix.putenv name "") movers;
      let begin_with launcher =
        put [ "home"; ".config"; "qubix"; "launcher" ] launcher;
        put [ "set" ] "";
        let _, status = run (at [ "qubix" ]) [ "launcher"; "begin" ] in
        (was_set (), status)
      in
      check "Qubix OS starts" (begin_with "qubix\n" = ("low\n", 0));
      check "the stock launcher sets it itself" (begin_with "" = ("", 0));
      (* The start goes on, with the brightness that was chosen. *)
      put_pin 1;
      put [ "home"; ".config"; "qubix"; "settings.conf" ] "brightness 70\n";
      put [ "lights"; "backlight"; "brightness" ] "0\n";
      check "a pin that fails stops no start" (begin_with "qubix\n" = ("low\n", 0));
      check "and the log says so" (Str_find.contains (Files.read (at [ "said" ])) "The light of the display may stay on");
      check "the brightness comes all the same" (Files.read (at [ "lights"; "backlight"; "brightness" ]) = "70\n");
      (* The same samples as in the test of kit/settings.zig, which reads the file later. Without a valid value it is all of the light. *)
      List.iter
        (fun (text, percent) ->
          put [ "home"; ".config"; "qubix"; "settings.conf" ] text;
          put [ "lights"; "backlight"; "brightness" ] "0\n";
          let started = begin_with "qubix\n" in
          check (Printf.sprintf "the brightness of %S" text) (snd started = 0 && Files.read (at [ "lights"; "backlight"; "brightness" ]) = Printf.sprintf "%d\n" percent))
        [ ("brightness 10\n", 10); ("brightness  10\n", 10); ("brightness\t10\n", 10); ("\tbrightness 10 \t\n", 10);
          ("brightness 10\r\nvolume 20\r\n", 10); ("brightness 010\n", 10); ("brightness 080\n", 80); ("brightness 100", 100);
          ("brightness 30\nbrightness 1\n", 30); ("brightness 30\nbrightness 60\nbrightness 110\nbrightness 65\nbrightness 0\n", 60);
          ("brightness 30\nbrightness 70 80\n", 30); ("brightness 30\n# brightness 70\nbrightnesses 70\nbrightness70\n", 30);
          ("brightness 20\nbrightness +40\n", 20); ("brightness 60\nbrightness 9_0\n", 60); ("brightness 1\n", 100); ("brightness +30\n", 100); ("", 100) ];
      (* A file of more than 8192 bytes, with the same samples as in kit/settings.zig. *)
      List.iter
        (fun (tail, size, percent) ->
          let start = "brightness 30\n#" in
          put [ "home"; ".config"; "qubix"; "settings.conf" ] (start ^ String.make (size - String.length start - String.length tail) 'x' ^ tail);
          put [ "lights"; "backlight"; "brightness" ] "0\n";
          let started = begin_with "qubix\n" in
          check (Printf.sprintf "the brightness of %d bytes with %S at the end" size tail)
            (snd started = 0 && Files.read (at [ "lights"; "backlight"; "brightness" ]) = Printf.sprintf "%d\n" percent))
        [ ("\nbrightness 100", 8191, 100); ("\nbrightness 100", 8192, 100); ("\nbrightness 100", 8193, 30); ("\nbrightness 80", 8193, 30);
          ("\nbrightness 100\n", 8193, 30); ("\nbrightness 100\nv", 8193, 100); ("\rbrightness 100\rv", 8193, 100);
          ("\nbrightness 60\nbrightness 100", 8201, 60) ];
      with_pipes "the settings" [ at [ "home"; ".config"; "qubix"; "settings.conf" ] ] (fun () ->
          put [ "lights"; "backlight"; "brightness" ] "0\n";
          check "a pipe has no brightness" (snd (begin_with "qubix\n") = 0 && Files.read (at [ "lights"; "backlight"; "brightness" ]) = "100\n"));
      Sys.remove (at [ "home"; ".config"; "qubix"; "settings.conf" ]);
      put [ "home"; ".config"; "qubix"; "settings.conf" ] (String.make 8193 'x');
      check "one long line has no brightness" (snd (begin_with "qubix\n") = 0 && Files.read (at [ "lights"; "backlight"; "brightness" ]) = "100\n");
      (* The file is looked for in the same order as in the test of kit/settings.zig. *)
      put [ "home"; ".config"; "qubix"; "settings.conf" ] "brightness 20\n";
      let brightness_with what percent =
        put [ "lights"; "backlight"; "brightness" ] "0\n";
        let started = begin_with "qubix\n" in
        check ("the brightness with " ^ what) (snd started = 0 && Files.read (at [ "lights"; "backlight"; "brightness" ]) = Printf.sprintf "%d\n" percent)
      in
      List.iter
        (fun (variable, value, file, percent) ->
          Unix.putenv variable (at value);
          brightness_with (variable ^ " and no file there") 100;
          put file (Printf.sprintf "brightness %d\n" percent);
          brightness_with variable percent)
        [ ("XDG_CONFIG_HOME", [ "moved here" ], [ "moved here"; "qubix"; "settings.conf" ], 60);
          ("QUBIX_HOME", [ "sample" ], [ "sample"; ".config"; "qubix"; "settings.conf" ], 40);
          ("QUBIX_SETTINGS", [ "own.conf" ], [ "own.conf" ], 30) ];
      List.iter (fun name -> Unix.putenv name "") movers;
      brightness_with "nothing moved" 20;
      (* A light that doesn't say its range stays as it is, and the launcher comes. Few steps are never darkness. *)
      put [ "path"; "systemctl" ] ~mode:0o755 "#!/bin/sh\ncase \"$*\" in *is-failed*) exit 1;; *show*) echo ActiveState=inactive;; *start*|*stop*) echo \"$*\" >> \"$FAKE/asked\";; esac\n";
      let light () = Files.read (at [ "lights"; "backlight"; "brightness" ]) in
      List.iter
        (fun (max, chosen, half) ->
          let label = match max with None -> "no range" | Some text -> Printf.sprintf "a range of %S" text in
          let range = at [ "lights"; "backlight"; "max_brightness" ] in
          if Sys.file_exists range then Sys.remove range;
          Option.iter (put [ "lights"; "backlight"; "max_brightness" ]) max;
          put [ "home"; ".config"; "qubix"; "settings.conf" ] "brightness 10\n";
          put [ "lights"; "backlight"; "brightness" ] "91\n";
          check (label ^ " stops no start") (snd (begin_with "qubix\n") = 0 && light () = chosen);
          put [ "lights"; "backlight"; "brightness" ] "0\n";
          put [ "asked" ] "";
          let _, status = run (at [ "qubix" ]) [ "launcher"; "return" ] in
          check (label ^ " stops no return")
            (status = 0 && light () = half && Files.read (at [ "asked" ]) = "--user stop qubix.service\n--user start APPLaunch.service\n"))
        [ (None, "91\n", "0\n"); (Some "", "91\n", "0\n"); (Some "0\n", "91\n", "0\n"); (Some "x\n", "91\n", "0\n");
          (Some "1\n", "1\n", "1\n"); (Some "5\n", "1\n", "3\n"); (Some "100\n", "10\n", "50\n"); (Some "255\n", "26\n", "128\n") ];
      List.iter (fun (name, value) -> Unix.putenv name value) moved;
      Unix.putenv "HOME" home)

(* A stand-in that looks for the pattern in the command lines of the file "processes". Without the file nothing runs. *)
let pgrep = {|if [ -e "$FAKE/pgrep-status" ]; then exit "$(cat "$FAKE/pgrep-status")"; fi
[ "$1" = -f ] && [ -e "$FAKE/processes" ] && grep -Eq "$2" "$FAKE/processes"|}

(* Command lines that are a test copy or its script, and some that aren't. *)
let test_copies = [ "/home/ada/qubix-dev/bin/qubix-system"; "/home/eve/qubix-dev/bin/qubix-system"; "sh /home/ada/qubix-dev/device.sh run "; "/usr/bin/sh /home/ada/qubix-dev/device.sh run pet" ]

let no_test_copies =
  [ "/usr/lib/qubix/qubix-system"; "vim /home/ada/qubix-dev/bin/qubix-system"; "/home/ada/qubix-dev/bin/qubix-calculator"; "sh /home/ada/qubix-dev/device.sh start"; "sh -s -- stop"; "tail -f /home/ada/qubix-dev/qubix.log" ]

(* The scripts of the package can't share a file, as dpkg runs postrm when the others are gone. *)
let shared_functions () =
  let functions name files =
    List.map
      (fun file ->
        let text = Files.read (Filename.concat (repository ()) ("packaging/" ^ file)) in
        match Str_find.index_from text 0 ("\n" ^ name ^ "() {\n") with
        | Some start -> String.sub text start (Option.get (Str_find.index_from text start "\n}\n") - start)
        | None -> failwith (file ^ " has no " ^ name))
      files
  in
  let same name files = check ("one rule: " ^ name) (List.length (List.sort_uniq compare (functions name files)) = 1) in
  same "test_copy_runs" [ "qubix"; "prerm"; "postrm" ];
  same "whose" [ "postinst"; "postrm" ];
  same "display_programs" [ "qubix"; "prerm" ];
  List.iter (fun name -> same name [ "prerm"; "postinst"; "postrm" ]) [ "sessions"; "as_user"; "has_ended" ]

(* Who gets the screen when something fails: the launcher comes first, then what is saved about it. *)
let launchers () =
  let programs =
    [
      ("id", "echo 1000");
      (* It refuses what a file names, and answers what the state of Qubix OS is. *)
      ( "systemctl",
        {|shift
case "$1" in cat | reset-failed) exit 0 ;; esac
for word in $(cat "$FAKE/refused" 2>/dev/null); do case " $* " in *" $word "*) echo "$* (refused)" >>"$FAKE/asked"; exit 1 ;; esac; done
case "$1" in
is-failed) [ "$(cat "$FAKE/state")" = failed ] ;;
is-active) [ "$(cat "$FAKE/state")" = active ] ;;
show) if [ "$(cat "$FAKE/state")" = unknown ]; then exit 1; fi; echo "ActiveState=$(cat "$FAKE/state")" ;;
*)
  echo "$*" >>"$FAKE/asked"
  if [ "$1" = stop ] && [ "$(cat "$FAKE/state")" != unknown ]; then echo inactive >"$FAKE/state"; fi ;;
esac|} );
      ("pgrep", pgrep);
    ]
  in
  with_stand_ins "launcher" programs (fun ~at ~put ~run ->
      put [ "qubix" ]
        (Commands.replace_all [ ("/sys/class/backlight", at [ "lights" ]) ] (Files.read (Filename.concat (repository ()) "packaging/qubix")));
      let home = Sys.getenv "HOME" in
      Unix.putenv "HOME" (at [ "home" ]);
      Unix.putenv "XDG_RUNTIME_DIR" (at [ "run" ]);
      let config = [ "home"; ".config"; "qubix" ] and marker = [ "run"; "qubix-launcher" ] in
      let there path = Sys.file_exists (at path) in
      (* [saves]: whether the folder of the settings can be written. *)
      let asked ?(state = "active") ?(refused = "") ?(saves = true) ?(has_screen = true) arguments =
        Files.remove (at [ "home" ]);
        Files.remove (at [ "run" ]);
        Files.make_folder (at [ "run" ]);
        if saves then put (config @ [ "launcher" ]) "qubix\n" else put config "no folder";
        if has_screen then put marker "";
        put [ "state" ] state;
        put [ "refused" ] refused;
        put [ "asked" ] "";
        let said, status = run (at [ "qubix" ]) ("launcher" :: arguments) in
        (String.split_on_char '\n' (String.trim (Files.read (at [ "asked" ]))), said, status)
      in
      let is label expected status (asked, said, ended) =
        check (Printf.sprintf "%s: %s, %S, %d" label (String.concat " | " asked) said ended) (asked = expected && ended = status);
        said
      in
      let back = [ "stop qubix.service"; "start APPLaunch.service" ] in
      check "a return says nothing" (is "return" back 0 (asked [ "return" ]) = "");
      check "it leaves the default" (there (config @ [ "launcher" ]) && (not (there marker)) && not (there (config @ [ "launcher-reason" ])));
      check "many crashes" (is "crashes" back 0 (asked ~state:"failed" [ "return" ]) = "");
      check "they change the default, with a reason" ((not (there (config @ [ "launcher" ]))) && (not (there marker)) && there (config @ [ "launcher-reason" ]));
      let said = is "crashes, and nothing can be saved" back 1 (asked ~state:"failed" ~saves:false [ "return" ]) in
      check "the log says so" (Str_find.contains said "couldn't be saved as the default" && not (there marker));
      ignore (is "a stop that fails after crashes" [ "stop qubix.service (refused)"; "start APPLaunch.service" ] 0 (asked ~state:"failed" ~refused:"stop" [ "return" ]));
      ignore (is "a start that fails" [ "stop qubix.service"; "start APPLaunch.service (refused)" ] 1 (asked ~state:"failed" ~refused:"start" [ "return" ]));
      check "the default changes all the same" (not (there (config @ [ "launcher" ])));
      ignore (is "a stop that fails while Qubix OS runs" [ "stop qubix.service (refused)" ] 1 (asked ~refused:"stop" [ "return" ]));
      check "Qubix OS keeps the screen" (there marker);
      List.iter
        (fun refused ->
          let _, said, status = asked ~state:"unknown" ~refused [ "return" ] in
          check (Printf.sprintf "no answer about Qubix OS: %S" said) (status = 1 && there marker && Str_find.contains said "may still have the screen" && not (Str_find.contains (Files.read (at [ "asked" ])) "APPLaunch")))
        [ ""; "stop" ];

      (* postinst brings the choice back, also for a user whose services don't answer. *)
      List.iter
        (fun refused ->
          let _, said, status = asked ~has_screen:false ~refused [ "restore" ] in
          check (Printf.sprintf "restore: %S" said) (said = "" && status = 0 && Files.read (at (config @ [ "launcher" ])) = "qubix\n" && not (there marker)))
        [ ""; "qubix-launcher.service" ];
      let _, _, status = asked ~saves:false [ "restore" ] in
      check "a choice that can't be saved" (status <> 0);

      let session = "start qubix-launcher.service" and opens = "start --no-block qubix.service" and returns = "start --no-block qubix-return.service" in
      ignore (is "open" [ session; opens ] 0 (asked ~has_screen:false [ "open"; "qubix" ]));
      check "the file says that Qubix OS may start" (there marker);
      ignore (is "a refused start" [ session; opens ^ " (refused)" ] 1 (asked ~has_screen:false ~refused:"qubix.service" [ "open"; "qubix" ]));
      check "the stock launcher may start again" (not (there marker));
      ignore (is "a refused start of the one that runs" [ session; opens ^ " (refused)" ] 1 (asked ~refused:"qubix.service" [ "open"; "qubix" ]));
      check "it keeps the screen" (there marker);
      ignore (is "back" [ session; returns ] 0 (asked [ "open"; "stock" ]));
      ignore (is "back without the choice" [ session ^ " (refused)"; returns ] 0 (asked ~refused:"qubix-launcher.service" [ "open"; "stock" ]));
      ignore (is "no Qubix OS without the choice" [ session ^ " (refused)" ] 1 (asked ~has_screen:false ~refused:"qubix-launcher.service" [ "open"; "qubix" ]));

      check "set" (is "set" [ session ] 0 (asked [ "set"; "stock" ]) = "The default is Stock.\nIt applies on the next boot.\n" && not (there (config @ [ "launcher" ])));
      ignore (is "set and open" [ session; returns ] 0 (asked [ "set"; "stock"; "--now" ]));
      let said = is "a default that can't be saved" [ session ] 1 (asked ~saves:false [ "set"; "stock" ]) in
      check "it says so, and nothing else" (Str_find.contains said "The default couldn't be saved" && not (Str_find.contains said "The default is"));
      ignore (is "the screen comes back all the same" [ session; returns ] 1 (asked ~saves:false [ "set"; "stock"; "--now" ]));

      (* One word too many, or an empty one, changes nothing. *)
      List.iter
        (fun arguments ->
          let said = is "too many words" [ "" ] 2 (asked arguments) in
          check "it says how it is used" (Str_find.contains said "Usage: qubix");
          check "nothing has changed" (there marker && there (config @ [ "launcher" ])))
        [ [ "set"; "stock"; "--now"; "--help" ]; [ "set"; "stock"; "--now"; "" ]; [ "set"; "stock"; "" ]; [ "open"; "stock"; "" ]; [ "open"; "stock"; ""; "x" ]; [ "status"; ""; ""; "x" ]; [ "return"; "" ]; [ "begin"; ""; ""; "" ] ];

      let status state = is "status" [ "" ] 0 (asked ~state [ "status" ]) in
      check "status" (status "active" = "Running    Qubix\nNext Boot  Qubix\n" && status "ended" = "Running    None\nNext Boot  Qubix\n");
      List.iter
        (fun line ->
          put [ "processes" ] (line ^ "\n");
          check ("status with " ^ line) (status "ended" = "Running    Test Copy\nNext Boot  Qubix\n");
          List.iter
            (fun arguments ->
              let said = is "a test copy keeps the screen" [ session ] 1 (asked arguments) in
              check "it says how to end it" (Str_find.contains said "End it first, with ./qubix stop"))
            [ [ "open"; "stock" ]; [ "open"; "qubix" ]; [ "set"; "stock"; "--now" ] ];
          check "the choice alone still works" (is "a choice beside a test copy" [ session ] 0 (asked [ "set"; "stock" ]) <> ""))
        test_copies;
      put [ "processes" ] (String.concat "\n" no_test_copies ^ "\n");
      check "other programs are none" (status "ended" = "Running    None\nNext Boot  Qubix\n");
      with_broken_tools ~at [ "pgrep" ] (fun broken ->
          check ("a service is known: " ^ broken) (status "active" = "Running    Qubix\nNext Boot  Qubix\n");
          let said = status "ended" in
          check (Printf.sprintf "status, and %s: %S" broken said)
            (Str_find.contains said "Running    Unknown\nNext Boot  Qubix\n" && Str_find.contains said "qubix: It can't be known whether a test copy has the screen");
          List.iter
            (fun arguments ->
              let said = is ("no launcher opens, and " ^ broken) [ session ] 1 (asked ~has_screen:false arguments) in
              check "it says why" (Str_find.contains said "It can't be known whether a test copy has the screen" && Str_find.contains said "Install the package procps.");
              check "Qubix OS may not start later either" (not (there marker)))
            [ [ "open"; "stock" ]; [ "open"; "qubix" ]; [ "set"; "stock"; "--now" ]; [ "set"; "qubix"; "--now" ] ];
          ignore (is "the choice alone still works" [ session ] 0 (asked [ "set"; "stock" ]));
          ignore (is "and the way back after crashes" back 0 (asked ~state:"failed" [ "return" ])));
      Files.remove (at [ "processes" ]);
      (* A pipe in the place of a file holds up no start of a session, and a new choice takes its place. *)
      let default = at (config @ [ "launcher" ]) and reason = at (config @ [ "launcher-reason" ]) in
      let is_file path = Files.kind path = Files.File in
      let launcher arguments = run (at [ "qubix" ]) ("launcher" :: arguments) in
      ignore (asked [ "status" ]);
      with_pipes "the launchers" [ default; reason; at marker ] (fun () ->
          check "a pipe is no choice" (snd (launcher [ "begin" ]) = 0 && not (there marker));
          put [ "state" ] "ended";
          check "the status with pipes" (launcher [ "status" ] = ("Running    None\nNext Boot  Stock\n", 0));
          check "a choice over a pipe" (snd (launcher [ "set"; "qubix" ]) = 0 && is_file default && Files.read default = "qubix\n"));
      with_pipes "the marks" [ at marker; reason ] (fun () ->
          check "a start over a pipe" (snd (launcher [ "begin" ]) = 0 && is_file (at marker));
          put [ "state" ] "failed";
          check "a reason over a pipe" (snd (launcher [ "return" ]) = 0 && (not (there marker)) && is_file reason));
      with_pipes "the mark of an open launcher" [ at marker ] (fun () -> check "an open over a pipe" (snd (launcher [ "open"; "qubix" ]) = 0 && is_file (at marker)));
      Unix.putenv "HOME" home)

(* Who has the screen while a test copy starts and ends. The programs are stand-ins, and files say what runs: "copy" is the test
   copy, "keeper" its script, and the folder "units" has the launchers that run. *)
let handoff_programs =
  [
    ("id", {|if [ "$1" = -u ]; then echo 1000; else exec /usr/bin/id -un; fi|});
    ("getent", {|echo "$2:x:1000:1000::$FAKE/user:/bin/sh"|});
    ("stat", "echo 1000");
    ("sleep", {|rm -f "$FAKE/slow"; exec /bin/sleep 0.02|});
    ("flock", {|[ ! -e "$FAKE/locked" ]|});
    ( "ls",
      {|draws() { echo "l 1 ada /proc/$1/fd/5 -> /dev/fb0"; }
case "$1 $2" in
"-l /proc/99999997/fd") if [ -e "$FAKE/copy" ] && [ -e "$FAKE/draws" ]; then draws 99999997; fi ;;
"-ld /proc/"*)
  if [ -e "$FAKE/copy" ] && [ -e "$FAKE/draws" ]; then draws 99999997; fi
  if [ -e "$FAKE/units/APPLaunch.service" ] && [ ! -e "$FAKE/slow" ]; then draws 99999998; fi
  if [ -e "$FAKE/other" ]; then draws 99999999; fi ;;
*) exec /bin/ls "$@" ;;
esac|} );
    ("pgrep", {|if [ -e "$FAKE/pgrep-status" ]; then exit "$(cat "$FAKE/pgrep-status")"; fi
case "$2" in *qubix-system) [ -e "$FAKE/copy" ] && echo 99999997 ;; *"device\.sh run") [ -e "$FAKE/keeper" ] ;; *) exit 1 ;; esac|});
    ("pkill", {|if [ -e "$FAKE/pkill-status" ]; then exit "$(cat "$FAKE/pkill-status")"; fi
echo "end $2" >>"$FAKE/ends"; if [ -e "$FAKE/stubborn" ]; then exit 1; fi; case "$2" in *qubix-system) rm "$FAKE/copy" 2>/dev/null ;; *) exit 1 ;; esac|});
    ( "systemctl",
      {|shift
case "$1" in
is-active) [ -e "$FAKE/units/$3" ]; exit ;;
stop) echo "stop $2" >>"$FAKE/events"; [ -e "$FAKE/units/$2" ] || exit 5; [ ! -e "$FAKE/keeps" ] || exit 1; rm "$FAKE/units/$2" ;;
start) if [ -e "$FAKE/too-often" ]; then echo "refused $2" >>"$FAKE/events"; exit 1; fi; echo "start $2" >>"$FAKE/events"; : >"$FAKE/units/$2" ;;
reset-failed) [ -e "$FAKE/never" ] || rm -f "$FAKE/too-often" ;;
esac|} );
    ( "systemd-run",
      {|[ ! -e "$FAKE/no-unit" ] || exit 1
while case "$1" in --*) true ;; *) false ;; esac; do shift; done
: >"$FAKE/keeper"
{ "$@"; rm -f "$FAKE/keeper"; } >/dev/null 2>&1 </dev/null &|} );
    ("setsid", {|[ ! -e "$FAKE/no-unit-at-all" ] || exit 1; shift; : >"$FAKE/keeper"; "$@"; rm -f "$FAKE/keeper"|});
  ]

let handoff () =
  with_stand_ins "handoff" handoff_programs (fun ~at ~put ~run ->
      Unix.putenv "QUBIX_DEVICE_UID" "1000";
      (* The device has dash. *)
      if Sys.file_exists "/bin/dash" then Unix.symlink "/bin/dash" (at [ "path"; "sh" ]);
      let dir = [ "user"; "qubix-dev" ] in
      let script = at (dir @ [ "device.sh" ]) in
      put (dir @ [ "device.sh" ]) (Commands.replace_all [ ("/sys/class/backlight", at [ "lights" ]) ] Device.script);
      put ~mode:0o755
        (dir @ [ "bin"; "qubix-system" ])
        {|#!/bin/sh
echo "test copy" >>"$FAKE/events"
if [ -e "$FAKE/units/APPLaunch.service" ] || [ -e "$FAKE/copy" ]; then echo "two at once" >>"$FAKE/events"; fi
if (: <&8) 2>/dev/null; then echo "it has the lock" >>"$FAKE/events"; fi
echo hello
: >"$FAKE/copy"
. "$FAKE/plays"
|};
      let there name = Sys.file_exists (at [ name ]) in
      let launcher () = Sys.file_exists (at [ "units"; "APPLaunch.service" ]) in
      let wait_until label ready =
        let deadline = Unix.gettimeofday () +. 10. in
        while (not (ready ())) && Unix.gettimeofday () < deadline do Unix.sleepf 0.01 done;
        check label (ready ())
      in
      let plays = {|: >"$FAKE/draws"; while [ -e "$FAKE/copy" ]; do /bin/sleep 0.01; done; exit "$(cat "$FAKE/ending" 2>/dev/null || echo 0)"|} in
      (* The files in [with_] are there: what fails. *)
      let begin_anew ?(unit = "APPLaunch.service\n") ?(launcher = true) ?(plays = plays) with_ =
        Files.remove (at [ "copy" ]);
        wait_until "the last test copy ends" (fun () -> not (there "keeper"));
        List.iter
          (fun name -> Files.remove (at [ name ]))
          [ "units"; "events"; "ends"; "draws"; "other"; "stubborn"; "keeps"; "too-often"; "never"; "no-unit"; "no-unit-at-all"; "locked"; "ending"; "user/qubix-dev/qubix.log" ];
        Files.make_folder (at [ "units" ]);
        put (dir @ [ "stock-unit" ]) unit;
        if launcher then put [ "units"; "APPLaunch.service" ] "";
        put [ "events" ] "";
        put [ "plays" ] plays;
        List.iter (fun name -> put [ name ] "") with_
      in
      let events () = List.filter (( <> ) "") (String.split_on_char '\n' (Files.read (at [ "events" ]))) in
      let is label arguments expected status =
        let said, ended = run script arguments in
        check (Printf.sprintf "%s: %S, %d, %s" label said ended (String.concat " | " (events ()))) (List.for_all (Str_find.contains said) expected && ended = status)
      in
      let happened label expected = check (Printf.sprintf "%s: %s" label (String.concat " | " (events ()))) (events () = expected) in

      begin_anew [];
      is "nothing to stop" [ "stop" ] [ "Qubix isn't running." ] 0;
      is "a start" [ "start" ] [ "started" ] 0;
      happened "the launcher ends first" [ "stop APPLaunch.service"; "test copy" ];
      is "a second start" [ "start" ] [ "started" ] 0;
      happened "each one ends before the next starts" [ "stop APPLaunch.service"; "test copy"; "start APPLaunch.service"; "stop APPLaunch.service"; "test copy" ];
      put [ "events" ] "";
      is "a stop" [ "stop" ] [ "Stopped Qubix." ] 0;
      happened "the launcher is back" [ "start APPLaunch.service" ];
      check "nothing else runs" (launcher () && (not (there "copy")) && not (there "keeper"));

      (* The old one can't be ended. *)
      begin_anew [];
      is "one runs" [ "start" ] [ "started" ] 0;
      put [ "events" ] "";
      put [ "stubborn" ] "";
      is "a stop that is refused" [ "stop" ] [ "error: The test copy still runs" ] 1;
      is "no second one starts" [ "start" ] [ "error: The test copy from before still runs" ] 1;
      happened "nothing has changed" [];

      (* A push asks for the end before it writes anything. The launcher is back then, also if the push goes no further. *)
      begin_anew [];
      is "nothing to end" [ "end" ] [ "ended" ] 0;
      happened "the launcher goes on" [];
      is "one runs" [ "start" ] [ "started" ] 0;
      put [ "events" ] "";
      put [ "stubborn" ] "";
      is "an end that is refused" [ "end" ] [ "error: The test copy from before still runs"; "so nothing was sent" ] 1;
      happened "it goes on" [];
      check "with its script" (there "copy" && there "keeper");
      Files.remove (at [ "stubborn" ]);
      is "an end" [ "end" ] [ "ended" ] 0;
      happened "the launcher comes back" [ "start APPLaunch.service" ];
      check "its script has ended too" (launcher () && (not (there "copy")) && not (there "keeper"));
      begin_anew ~launcher:false [ "copy"; "slow" ];
      is "an end without its script" [ "end" ] [ "ended" ] 0;
      check "the launcher is on the screen" (launcher () && not (there "slow"));
      begin_anew ~launcher:false [ "copy"; "too-often"; "never" ];
      is "a launcher that doesn't come back stops no push" [ "end" ] [ "The launcher from before, APPLaunch.service, didn't come back."; "ended" ] 0;

      (* Nobody can tell what runs, before anything runs and beside a test copy. Nothing starts or ends then. *)
      let unknown = "error: It can't be known whether Qubix OS runs on the device" in
      let refused commands broken =
        put [ "events" ] "";
        List.iter (fun command -> is (Printf.sprintf "%s, and %s" command broken) [ command ] [ unknown; "Install the package procps" ] 1) commands;
        happened ("nothing has changed, and " ^ broken) []
      in
      let all = [ "where"; "start"; "run"; "end"; "stop"; "state" ] in
      begin_anew [];
      with_broken_tools ~at [ "pgrep" ] (refused all);
      without_tools ~at [ "pkill" ] (fun () -> refused all "pkill is missing");
      check "the launcher goes on" (launcher () && not (there "keeper"));
      is "one runs" [ "start" ] [ "started" ] 0;
      with_broken_tools ~at [ "pgrep" ] (refused all);
      without_tools ~at [ "pkill" ] (fun () -> refused all "pkill is missing");
      List.iter (fun status -> put [ "pkill-status" ] status; refused [ "start"; "end"; "stop" ] ("pkill ends with " ^ status)) [ "2"; "3"; "126" ];
      Files.remove (at [ "pkill-status" ]);
      check "the test copy goes on" (there "copy" && there "keeper" && (not (launcher ())) && not (there "ends"));
      (* The answers stop while the new test copy opens. Its script brings the launcher back later, and nobody else does. *)
      begin_anew ~plays:({|echo 2 >"$FAKE/pgrep-status"; |} ^ plays) [];
      is "no answer after the start" [ "start" ] [ unknown ] 1;
      happened "no launcher comes beside it" [ "stop APPLaunch.service"; "test copy" ];
      Files.remove (at [ "pgrep-status" ]);
      is "a stop when it is known again" [ "stop" ] [ "Stopped Qubix." ] 0;
      check "the launcher is back" (launcher ());

      (* The launcher keeps the screen, or somebody else does. *)
      begin_anew [ "keeps" ];
      is "a launcher that goes on" [ "start" ] [ "error: The test copy didn't start. Its log ends with:"; "Another program keeps the screen" ] 1;
      happened "no second one draws" [ "stop APPLaunch.service"; "start APPLaunch.service" ];
      begin_anew ~launcher:false [ "other" ];
      is "another program" [ "start" ] [ "error: The test copy didn't start."; "Another program keeps the screen" ] 1;
      happened "the launcher doesn't start beside it" [ "stop APPLaunch.service" ];

      (* No launcher is no error. *)
      begin_anew ~unit:"gone.service\n" ~launcher:false [];
      is "a launcher that isn't there" [ "start" ] [ "started" ] 0;
      begin_anew ~unit:"" ~launcher:false [];
      is "no launcher" [ "start" ] [ "started" ] 0;
      happened "nothing is stopped" [ "test copy" ];

      (* The test copy doesn't come. *)
      begin_anew [ "no-unit"; "no-unit-at-all" ];
      is "no script" [ "start" ] [ "error: The test copy didn't start."; "couldn't start its script" ] 1;
      check "the launcher goes on" (launcher () && events () = []);
      begin_anew [ "no-unit" ];
      is "without a unit of its own" [ "start" ] [ "started" ] 0;
      begin_anew ~plays:{|rm "$FAKE/copy"; exit 3|} [];
      is "it ends at once" [ "start" ] [ "error: The test copy didn't start. Its log ends with:"; "hello"; "qubix-system ended with status 3" ] 1;
      check "the launcher comes back" (launcher ());
      begin_anew ~plays:{|: >"$FAKE/draws"; /bin/sleep 0.005; rm "$FAKE/copy"; exit 3|} [];
      is "it ends right after its first picture" [ "start" ] [ "error: The test copy didn't start." ] 1;
      begin_anew ~plays:{|while [ -e "$FAKE/copy" ]; do /bin/sleep 0.01; done|} [];
      is "it never draws" [ "start" ] [ "error: The test copy didn't start." ] 1;
      check "it doesn't stay, and the launcher does" (launcher () && not (there "copy"));
      begin_anew ~plays:{|rm "$FAKE/copy"; : >"$FAKE/too-often"; : >"$FAKE/never"|} [];
      is "nor does the launcher" [ "start" ] [ "The launcher from before isn't there either: restart the device."; "The launcher from before, APPLaunch.service, couldn't be started." ] 1;

      (* A crash, and a launcher that systemd holds back at first. *)
      begin_anew [];
      is "it runs" [ "start" ] [ "started" ] 0;
      put [ "events" ] "";
      put [ "ending" ] "139";
      put [ "too-often" ] "";
      Files.remove (at [ "copy" ]);
      wait_until "the launcher is back after a crash" launcher;
      happened "at the second try" [ "refused APPLaunch.service"; "start APPLaunch.service" ];
      check "the log has it" (Str_find.contains (Files.read (at (dir @ [ "qubix.log" ]))) "ended with status 139");
      (* Its script was killed, so nobody brings the launcher back. *)
      begin_anew ~launcher:false [ "copy" ];
      is "a stop does it then" [ "stop" ] [ "Stopped Qubix." ] 0;
      check "the launcher is back" (launcher ());
      begin_anew ~launcher:false [ "copy"; "too-often"; "never" ];
      is "or says that it can't" [ "stop" ] [ "error: The test copy has ended, but the launcher from before, APPLaunch.service, didn't come back." ] 1;

      (* Two starts at once: the second script finds the lock, and leaves the launcher alone. *)
      begin_anew [ "locked" ];
      ignore (run script [ "run" ]);
      happened "one script at a time" [];
      begin_anew [])

(* Before Qubix OS starts, its service ends the stock launcher. One that goes on keeps the screen. *)
let service () =
  with_stand_ins "service" [ ("systemctl", {|case "$2" in stop) exit "$(cat "$FAKE/stops")" ;; show) cat "$FAKE/shown"; grep -q . "$FAKE/shown" ;; esac|}) ] (fun ~at ~put ~run ->
      let before = "ExecStartPre=/bin/sh -c '" in
      let lines = String.split_on_char '\n' (Files.read (Filename.concat (repository ()) "packaging/qubix.service")) in
      let line = List.find (String.starts_with ~prefix:before) lines in
      let start = String.length before in
      put [ "before" ] (Commands.replace_all [ ("/usr/bin/systemctl", "systemctl") ] (String.sub line start (String.length line - start - 1)));
      let tried ~stops shown =
        put [ "stops" ] (string_of_int stops);
        put [ "shown" ] shown;
        let said, status = run (at [ "before" ]) [] in
        check ("the service says nothing: " ^ said) (said = "");
        status = 0
      in
      check "a launcher that stops" (tried ~stops:0 "ActiveState=inactive\n");
      check "one that failed before" (tried ~stops:0 "ActiveState=failed\n");
      check "no such launcher" (tried ~stops:5 "ActiveState=inactive\n");
      check "a launcher that goes on" (not (tried ~stops:1 "ActiveState=active\n"));
      check "one that is still ending" (not (tried ~stops:1 "ActiveState=deactivating\n"));
      check "one that starts again" (not (tried ~stops:1 "ActiveState=activating\n"));
      check "no answer" (not (tried ~stops:1 "") && not (tried ~stops:0 "")))

(* The scripts of the package ask the sessions of this system only when it is this system that changes. *)
let maintainers () =
  if not Sys.win32 then
    let programs =
      [
        (* The services and the choice of each user are files. "deaf" has the users whose services don't answer, "stuck" those whose Qubix OS
           goes on, and "full" those whose home folder can't be written. *)
        ( "runuser",
          {|echo "$*" >>"$FAKE/asked"
for word; do case $word in XDG_RUNTIME_DIR=*) uid=${word##*/} ;; esac; done
listed() { grep -qx "$uid" "$FAKE/$1" 2>/dev/null; }
case "$*" in
*" launcher status") echo "Running    Any"; echo "Next Boot  $(cat "$FAKE/next-$uid" 2>/dev/null || echo Stock)" ;;
*" launcher set stock") echo Stock >"$FAKE/next-$uid" ;;
*" launcher restore") if listed full; then exit 1; fi; echo Qubix >"$FAKE/next-$uid" ;;
*" launcher open qubix") if listed deaf; then exit 1; fi; : >"$FAKE/run/$uid/qubix-launcher"; echo active >"$FAKE/unit-$uid-qubix.service" ;;
*" systemctl --user "*)
  if listed deaf; then exit 1; fi
  for unit; do :; done
  case "$*" in
  *" show "*) echo "ActiveState=$(cat "$FAKE/unit-$uid-$unit" 2>/dev/null || echo inactive)" ;;
  *" stop "*) if listed stuck; then exit 1; fi; rm -f "$FAKE/unit-$uid-$unit" ;;
  *" start "*) echo active >"$FAKE/unit-$uid-$unit" ;;
  esac ;;
esac|} );
        (* 1002 has no account any more, and nobody can say it for 1003. *)
        ("getent", {|case $2 in 0) echo root:x:0:0::/root:/bin/sh ;; 999) echo service:x:999:999::/:/bin/false ;; 1000) echo ada:x:1000:1000::/home/ada:/bin/sh ;; 1001) echo eve:x:1001:1001::/home/eve:/bin/sh ;; 1003) exit 3 ;; *) exit 2 ;; esac|});
        (* The processes in the stand-in for /proc have the number of their user. *)
        ("stat", {|echo "${3##*/}"|});
        ("pgrep", pgrep);
      ]
    in
    with_stand_ins "dpkg" programs (fun ~at ~put ~run ->
        let sockets = List.map (fun uid ->
            let socket = Unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
            Files.make_folder (at [ "run"; uid ]);
            (* The whole path may be too long for a socket. *)
            let here = Sys.getcwd () in
            Sys.chdir (at [ "run"; uid ]);
            Unix.bind socket (Unix.ADDR_UNIX "bus");
            Sys.chdir here;
            socket) [ "0"; "999"; "1000"; "1002"; "name" ]
        in
        let there path = Sys.file_exists (at path) in
        let marker uid = [ "run"; uid; "qubix-launcher" ] and unit uid name = [ Printf.sprintf "unit-%s-%s.service" uid name ] in
        let note uid = [ "updates"; "launcher-" ^ uid ] and stopped = [ "run"; "qubix-os-stopped" ] in
        let next uid = String.trim (Files.read (at [ "next-" ^ uid ])) in
        let runs uid = there (unit uid "qubix") and stock_runs uid = there (unit uid "APPLaunch") in
        let outside = "0::/user.slice\n" and inside = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/qubix.service\n" in
        let cgroup text = Files.remove (at [ "proc"; "self" ]); put [ "proc"; "self"; "cgroup" ] text in
        let others_are_left_alone () = check "no session of root, a service or nobody" (List.for_all (fun uid -> there (marker uid)) [ "0"; "999"; "1002"; "name" ]) in
        (* Nothing was removed yet, and Qubix OS has the screen of these users, who have chosen it. *)
        let begin_anew users =
          List.iter
            (fun uid ->
              List.iter (fun path -> Files.remove (at path)) [ unit uid "qubix"; unit uid "APPLaunch"; note uid; [ "next-" ^ uid ]; [ "proc"; uid ] ];
              if there [ "run"; uid ] then Files.remove (at (marker uid)))
            [ "1000"; "1001"; "1003" ];
          List.iter (fun name -> Files.remove (at [ name ])) [ "updates"; "deaf"; "stuck"; "full"; "processes" ];
          Files.remove (at stopped);
          cgroup outside;
          List.iter (fun uid -> put (marker uid) "") [ "0"; "999"; "1002"; "name" ];
          List.iter (fun uid -> put (marker uid) ""; put (unit uid "qubix") "active\n"; put [ "next-" ^ uid ] "Qubix\n") users
        in
        let script ?(root = "") name arguments =
          put [ "asked" ] "";
          (* No system may be touched, neither its sessions nor its firmware. *)
          put [ name ]
            (Commands.replace_all
               [ ("/run/user", at [ "run" ]); ("/run/qubix-os-stopped", at stopped); ("/usr/lib/firmware", at [ "firmware" ]); ("/proc/", at [ "proc" ] ^ "/"); ("/var/cache/qubix-updates", at [ "updates" ]); ("/etc/apt/sources.list.d", at [ "sources" ]) ]
               (Files.read (Filename.concat (repository ()) ("packaging/" ^ name))));
          Unix.putenv "DPKG_ROOT" root;
          let said, status = run (at [ name ]) arguments in
          Unix.putenv "DPKG_ROOT" "";
          (said, status, Files.read (at [ "asked" ]))
        in
        let quiet label name arguments =
          let said, status, asked = script name arguments in
          check (Printf.sprintf "%s: %s says nothing, %S, %d" label name said status) (said = "" && status = 0);
          asked
        in
        let says label text ?(ends = 0) name arguments =
          let said, status, asked = script name arguments in
          check (Printf.sprintf "%s: %S, %d" label said status) (Str_find.contains said text && status = ends);
          asked
        in
        let keeps_the_screen label uid = check (label ^ ": Qubix OS keeps the screen") (runs uid && there (marker uid) && not (stock_runs uid)) in
        Files.make_folder (at [ "root" ]);

        (* Another system, an update, and a package that dpkg only configures again later: nobody here is asked or stopped. *)
        begin_anew [ "1000" ];
        List.iter (fun (name, argument) -> check (name ^ " for another system") (script ~root:(at [ "root" ]) name [ argument ] = ("", 0, "")))
          [ ("prerm", "remove"); ("prerm", "deconfigure"); ("postrm", "remove"); ("postinst", "configure"); ("postinst", "abort-remove") ];
        List.iter (fun (name, argument) -> check (name ^ " " ^ argument) (quiet argument name [ argument ] = ""))
          [ ("prerm", "upgrade"); ("prerm", "deconfigure"); ("postinst", "abort-deconfigure"); ("postinst", "abort-remove"); ("postinst", "triggered") ];
        check "after installing, only the services are read again" (List.length (String.split_on_char '\n' (String.trim (quiet "installing" "postinst" [ "configure" ]))) = 1);
        keeps_the_screen "an update" "1000";
        check "the choice stays" (next "1000" = "Qubix");

        (* Removing from outside, and coming back. *)
        ignore (quiet "removing" "prerm" [ "remove" ]);
        check "Qubix OS has ended" (not (runs "1000") && not (there (marker "1000")) && next "1000" = "Stock" && there (note "1000"));
        others_are_left_alone ();
        ignore (quiet "removing" "postrm" [ "remove" ]);
        check "the stock launcher has the screen" (stock_runs "1000" && not (there stopped));
        ignore (script ~root:(at [ "root" ]) "postinst" [ "configure" ]);
        ignore (quiet "a new firmware" "postinst" [ "triggered" ]);
        check "neither another system nor a new firmware counts" (there (note "1000") && next "1000" = "Stock");
        ignore (quiet "coming back" "postinst" [ "configure" ]);
        check "the choice is back, and the screen stays" (next "1000" = "Qubix" && not (there (note "1000")) && stock_runs "1000" && not (runs "1000"));
        put [ "next-1000" ] "Stock\n";
        ignore (quiet "a second time" "postinst" [ "configure" ]);
        ignore (quiet "a second time" "prerm" [ "remove" ]);
        ignore (quiet "a second time" "postinst" [ "configure" ]);
        check "it counts only once" (next "1000" = "Stock");

        (* Whoever is logged out by then gets the choice back too. The folder of the notes may be gone, and one that can't be made costs nothing. *)
        begin_anew [ "1000" ];
        ignore (quiet "without the folder" "prerm" [ "remove" ]);
        check "the note is there all the same" (there (note "1000"));
        Unix.rename (at [ "run"; "1000"; "bus" ]) (at [ "bus" ]);
        put [ "full" ] "1000\n";
        ignore (says "a card without room" "couldn't be saved for the user with the ID 1000" "postinst" [ "configure" ]);
        check "the note waits" (there (note "1000") && next "1000" = "Stock");
        Files.remove (at [ "full" ]);
        put (note "1002") "";
        put (note "1003") "";
        put [ "full" ] "1003\n";
        ignore (says "nobody knows the user" "the ID 1003" "postinst" [ "configure" ]);
        check "logged out" (next "1000" = "Qubix" && not (there (note "1000")));
        check "the note of an account that is gone goes, and one that nobody can look up stays" (not (there (note "1002")) && there (note "1003"));
        Unix.rename (at [ "bus" ]) (at [ "run"; "1000"; "bus" ]);
        begin_anew [ "1000" ];
        put [ "updates" ] "no folder";
        ignore (quiet "no note" "prerm" [ "remove" ]);
        check "without a note the choice stays where it is" (next "1000" = "Qubix" && not (runs "1000"));

        (* The removal stops after prerm has done its work. *)
        begin_anew [ "1000" ];
        ignore (quiet "a removal that stops" "prerm" [ "remove" ]);
        ignore (quiet "a second try" "prerm" [ "remove" ]);
        check "both notes stay" (there (note "1000") && Files.read (at stopped) = "1000\n");
        ignore (quiet "the removal has stopped" "postinst" [ "abort-remove" ]);
        keeps_the_screen "a removal that stops" "1000";
        check "everything is as before" (next "1000" = "Qubix" && not (there (note "1000")) && not (there stopped));
        ignore (quiet "a removal that stops" "prerm" [ "remove" ]);
        put (unit "1000" "APPLaunch") "active\n";
        ignore (says "somebody has opened the stock launcher" "wasn't opened again" "postinst" [ "abort-remove" ]);
        check "it stays" (stock_runs "1000" && not (runs "1000") && next "1000" = "Qubix");

        (* Typed in the Terminal of the installed Qubix OS, or nobody knows. *)
        List.iter
          (fun (label, group, text) ->
            begin_anew [ "1000" ];
            (match group with Some text -> cgroup text | None -> Files.remove (at [ "proc"; "self" ]));
            let asked = says label text "prerm" [ "remove" ] in
            check (label ^ ": nothing stops") (next "1000" = "Stock" && not (Str_find.contains asked " stop "));
            ignore (quiet label "postrm" [ "remove" ]);
            keeps_the_screen label "1000")
          [ ("in Terminal", Some inside, "Qubix stays on the screen until you restart"); ("no answer of grep", None, "It can't be known whether this runs in Qubix's own Terminal") ];

        (* A Qubix OS that goes on, or whose services don't answer, keeps the file and the screen. *)
        List.iter
          (fun name ->
            begin_anew [ "1000" ];
            put [ name ] "1000\n";
            ignore (says name "Qubix OS couldn't be stopped" "prerm" [ "remove" ]);
            keeps_the_screen name "1000";
            ignore (says name "another launcher may have the screen" "postrm" [ "remove" ]);
            keeps_the_screen name "1000")
          [ "stuck"; "deaf" ];

        (* Two users, and one display. *)
        let socket = Unix.socket Unix.PF_UNIX Unix.SOCK_STREAM 0 in
        Files.make_folder (at [ "run"; "1001" ]);
        let here = Sys.getcwd () in
        Sys.chdir (at [ "run"; "1001" ]);
        Unix.bind socket (Unix.ADDR_UNIX "bus");
        Sys.chdir here;
        let draws uid = Files.make_folder (at [ "proc"; uid; "fd" ]); Unix.symlink "/dev/fb0" (at [ "proc"; uid; "fd"; "3" ]) in
        List.iter
          (fun (label, users, drawing, owner, other) ->
            begin_anew users;
            draws drawing;
            ignore (quiet label "prerm" [ "remove" ]);
            ignore (quiet label "postrm" [ "remove" ]);
            check (label ^ ": one stock launcher") (stock_runs owner && not (stock_runs other) && not (runs owner) && not (runs other));
            others_are_left_alone ())
          [ ("the first", [ "1000" ], "1000", "1000", "1001"); ("the second", [ "1001" ], "1001", "1001", "1000"); ("both, and the second draws", [ "1000"; "1001" ], "1001", "1001", "1000") ];
        begin_anew [ "1000"; "1001" ];
        ignore (quiet "both" "prerm" [ "remove" ]);
        ignore (quiet "both" "postinst" [ "abort-remove" ]);
        List.iter (keeps_the_screen "both, and the removal stops") [ "1000"; "1001" ];
        begin_anew [ "1000" ];
        cgroup inside;
        ignore (says "in Terminal, beside a second user" "Qubix stays" "prerm" [ "remove" ]);
        ignore (quiet "in Terminal, beside a second user" "postrm" [ "remove" ]);
        check "nobody else gets the screen" (runs "1000" && not (stock_runs "1001"));
        begin_anew [ "1000" ];
        put (unit "1001" "APPLaunch") "active\n";
        ignore (quiet "the other one has the stock launcher" "prerm" [ "remove" ]);
        ignore (says "the other one has the stock launcher" "another launcher may have the screen" "postrm" [ "remove" ]);
        check "it stays the only one" (not (stock_runs "1000"));

        (* In the Terminal of a test copy, and in a shell beside it. It would come back to a launcher that is gone. *)
        List.iter
          (fun (line, group) ->
            begin_anew [ "1000" ];
            put [ "processes" ] (String.concat "\n" no_test_copies ^ "\n" ^ line ^ "\n");
            cgroup group;
            check "nothing has changed" (says ("beside " ^ line) "End the test copy with ./qubix stop" ~ends:1 "prerm" [ "remove" ] = "");
            check "nor is anything restored" (quiet line "postinst" [ "abort-remove" ] = "");
            check "an update goes on" (quiet line "prerm" [ "upgrade" ] = "" && quiet line "postinst" [ "configure" ] <> "");
            keeps_the_screen line "1000";
            Files.remove (at (unit "1000" "qubix"));
            put stopped "1000\n";
            let asked = quiet line "postrm" [ "remove" ] in
            check "no launcher starts beside it" (Str_find.contains asked "daemon-reload" && not (stock_runs "1000")))
          (List.concat_map (fun line -> [ (line, "0::/system.slice/run-r1.service\n"); (line, outside) ]) test_copies);
        begin_anew [ "1000" ];
        put [ "processes" ] (String.concat "\n" no_test_copies ^ "\n");
        ignore (quiet "other programs don't count" "prerm" [ "remove" ]);
        ignore (quiet "other programs don't count" "postrm" [ "remove" ]);
        check "the stock launcher starts" (stock_runs "1000");
        (* A refusal would come back at every try. So the package goes, and whoever has the screen keeps it until the restart. *)
        with_broken_tools ~at [ "pgrep" ] (fun broken ->
            begin_anew [ "1000" ];
            let asked = says broken "It can't be known whether a test copy of Qubix OS runs" "prerm" [ "remove" ] in
            check (broken ^ ": the removal goes on") (next "1000" = "Stock" && not (Str_find.contains asked " stop "));
            keeps_the_screen broken "1000";
            ignore (quiet broken "postrm" [ "remove" ]);
            keeps_the_screen broken "1000";
            (* It broke only after prerm had stopped Qubix OS. *)
            Files.remove (at (unit "1000" "qubix"));
            put stopped "1000\n";
            ignore (says broken "The stock launcher wasn't started" "postrm" [ "remove" ]);
            check "no launcher starts" (not (stock_runs "1000"));
            check "an update says nothing of it" (quiet broken "prerm" [ "upgrade" ] = "");
            check "nor does another system" (script ~root:(at [ "root" ]) "prerm" [ "remove" ] = ("", 0, "") && script ~root:(at [ "root" ]) "postrm" [ "remove" ] = ("", 0, "")));
        List.iter Unix.close (socket :: sockets))

(* What compare reads from an app, with scripts in place of apps, and what it leaves behind. *)
let comparing () =
  let draws = {|cp "$FAKE/frame-$scale" "$QUBIX_FRAMEBUFFER"|} in
  let program ~draws ~ends answer =
    Printf.sprintf
      {|scale=1
draw() { %s; }
draw
echo $$ >"$FAKE/process"
while read -r line; do
  case "$line" in
  "scale "[1-4]) scale=${line#scale }; draw ;;
  "%s") exit ;;
  sync) %s ;;
  esac
done|}
      draws ends answer
  in
  with_stand_ins "compare" [ ("zig", "exit 0") ] (fun ~at ~put ~run:_ ->
      List.iter (fun scale -> put [ Printf.sprintf "frame-%d" scale ] (String.make (Compare.width * Compare.height * 2 * scale * scale) 'x')) [ 1; 4 ];
      let app ?(draws = draws) ?(ends = "no such key") name answer =
        put [ name; "app.conf" ] (Printf.sprintf "name = %s\nlanguage = zig\n" name);
        put ~mode:0o755 [ name; "zig-out"; "bin"; name ] ("#!/bin/sh\n" ^ program ~draws ~ends answer ^ "\n")
      in
      let steps = [ Compare.Send "tick 1"; Compare.frame "one"; Compare.frame "two" ] in
      let tried ?(patience = 5.) answer =
        app "one" answer;
        match Compare.run_program ~patience ~program:(at [ "one"; "zig-out"; "bin"; "one" ]) ~framebuffer:(at [ "framebuffer" ]) ~log:(at [ "log" ]) steps with
        | frames, ended -> Ok (List.map (fun (_, _, got) -> Option.map fst got) frames, ended)
        | exception Failure message -> Error message
      in
      let has_ended () = match Unix.kill (int_of_string (String.trim (Files.read (at [ "process" ])))) 0 with () -> false | exception Unix.Unix_error _ -> true in
      let good = Ok ([ Some "none"; Some "none" ], None) in
      check "an answer" (tried "echo sync none" = good);
      check "an answer right after another line" (tried {|printf 'note\nsync none\n'|} = good);
      check "an answer in two parts" (tried {|printf 'note\nsy'; sleep 0.1; printf 'nc none\n'|} = good);
      check "two answers at once" (tried {|[ -e "$FAKE/both" ] || printf 'sync 16\nsync 33\n'; : >"$FAKE/both"|} = Ok ([ Some "16"; Some "33" ], None));
      check "an app that ends" (tried "exit 3" = Ok ([ None; None ], Some "exited with 3"));
      check "an app that goes on after its end" (tried ~patience:0.5 "echo sync none; exec <&-; while :; do :; done" = Ok ([ Some "none"; None ], Some "didn't end within 0.5 seconds"));
      check "it is ended" (has_ended ());
      List.iter
        (fun (label, answer) ->
          let start = Unix.gettimeofday () in
          let result = tried ~patience:0.5 answer in
          check label (match result with Error text -> Str_find.contains text "didn't answer within 0.5 seconds" | Ok _ -> false);
          check (label ^ ", in time") (Unix.gettimeofday () -. start < 4.);
          check (label ^ ", and it has ended") (has_ended ()))
        [ ("no answer", ":"); ("half an answer", "printf 'sync no'"); ("other lines without end", "while :; do echo note; done") ];

      (* The whole command, in a folder for temporary files of its own. *)
      app "one" "echo sync none";
      app "two" "echo sync none";
      let temporary = Filename.get_temp_dir_name () in
      Files.make_folder (at [ "temporary" ]);
      Filename.set_temp_dir_name (at [ "temporary" ]);
      let compare () = Commands.compare ~root:(at []) ~cwd:(at []) ~only:[] ~fuzz:0 [ "./one"; "./two" ] in
      let left () = Array.to_list (Sys.readdir (at [ "temporary" ])) in
      check "the same" (match compare () with Ok text -> Str_find.contains text "are all the same" | Error text -> failwith text);
      check "nothing is left" (left () = []);
      app "two" "echo sync 16";
      (match (compare (), left ()) with
      | Error text, [ name ] ->
          check "a difference names its folder" (Str_find.contains text (at [ "temporary"; name ]));
          check "which is the user's alone" ((Unix.stat (at [ "temporary"; name ])).st_perm = 0o700);
          Files.remove (at [ "temporary"; name ])
      | _ -> failwith "a difference");
      (* What can't be compared is refused before anything of it is read, whichever comes first. *)
      put [ "demos"; "app.conf" ] "name = demos\nlanguage = zig\n";
      put [ "demos"; "src"; "demos"; "one.zig" ] "";
      let refuses_all label arguments =
        check label
          (match Commands.compare ~root:(at []) ~cwd:(at []) ~only:[] ~fuzz:0 arguments with
          | Error text -> Str_find.contains text (if List.length arguments < 2 then "needs two apps or more" else "needs apps of one kind")
          | Ok _ | (exception Sys_error _) -> false)
      in
      refuses_all "a starter, then a catalogue" [ "./one"; "./demos" ];
      refuses_all "a catalogue, then a starter" [ "./demos"; "./one" ];
      refuses_all "one app" [ "./nothing" ];
      refuses_all "no app" [];
      (* Each app has to draw, and what another one drew is no picture of its own. *)
      let refuses label ~name ~says =
        (match compare () with
        | Error text -> check (Printf.sprintf "%s: %S" label text) (Str_find.contains text (at [ name; "zig-out"; "bin"; name ]) && Str_find.contains text says)
        | Ok text -> failwith (label ^ ": " ^ text)
        | exception failure -> failwith (label ^ ": " ^ Printexc.to_string failure));
        List.iter (fun name -> Files.remove (at [ "temporary"; name ])) (left ())
      in
      let both ?draws ?ends answer = List.iter (fun name -> app ?draws ?ends name answer) [ "one"; "two" ] in
      both "exit 0";
      refuses "both end at once" ~name:"one" ~says:"ended before it drew its first picture";
      both ~draws:":" "echo sync none";
      refuses "no picture" ~name:"one" ~says:"it drew no picture";
      List.iter
        (fun bytes ->
          both ~draws:(Printf.sprintf {|head -c %d "$FAKE/frame-4" >"$QUBIX_FRAMEBUFFER"|} bytes) "echo sync none";
          refuses (Printf.sprintf "%d bytes" bytes) ~name:"one" ~says:(Printf.sprintf "its frame has %d bytes" bytes))
        [ 0; 2; 217_600 ];
      app "one" "echo sync none";
      app ~draws:":" "two" "echo sync none";
      refuses "only the first one draws" ~name:"two" ~says:"it drew no picture";
      both ~draws:{|cp "$FAKE/frame-1" "$QUBIX_FRAMEBUFFER"|} "echo sync none";
      refuses "the scale" ~name:"one" ~says:{|it drew at scale 1 after "scale 4"|};
      both ~ends:"key down x" "echo sync none";
      check "both end at the same key" (match compare () with Ok text -> Str_find.contains text "are all the same" | Error text -> failwith text);
      app "two" "echo sync none";
      check "only one of them ends" (match compare () with Error text -> Str_find.contains text "Only the reference had quit." | Ok _ -> false);
      List.iter (fun name -> Files.remove (at [ "temporary"; name ])) (left ());
      Sys.remove (at [ "two"; "zig-out"; "bin"; "two" ]);
      check "an app that can't start" (match compare () with Ok _ -> false | Error _ -> true | exception Unix.Unix_error _ -> true);
      Filename.set_temp_dir_name temporary)

(* The live screen, with stand-ins for adb, ffplay, ffmpeg and the program on the device. As with a cable, the program there isn't
   a child of adb and only hears that nobody reads any more. *)
let mirror_programs =
  let system = "PATH=\"$PATH:/usr/bin:/bin\"\n" in
  [
    ( "adb",
      system
      ^ {|echo $$ >"$FAKE/adb"
if [ "$1" = -s ]; then echo "$2" >"$FAKE/serial"; shift 2; fi
case "$1" in
devices) printf 'List of devices attached\none\tdevice\n' ;;
exec-out) shift; rm -f "$FAKE/cable"; mkfifo "$FAKE/cable"
  (exec sh -c "$*") >"$FAKE/cable" 2>&1 </dev/null &
  echo $! >"$FAKE/device"
  exec cat "$FAKE/cable" ;;
esac|} );
    ("python3", system ^ {|. "$FAKE/sends"|});
    ("ffplay", system ^ {|echo $$ >"$FAKE/ffplay"; echo "$*" >"$FAKE/window"; . "$FAKE/plays"|});
    ("ffmpeg", system ^ {|echo $$ >"$FAKE/ffmpeg"; echo "$*" >"$FAKE/recorder"; . "$FAKE/records"|});
  ]

let mirroring () =
  let device = "320 170 0 640 16 0 0 11 5 0 5 6 0 0 5 0" in
  let format = Mirror.parse_format in
  let known = { Mirror.width = 320; height = 170; left = 0; row = 640; bytes = 2; pixels = "rgb565le" } in
  check "the format of the device" (format (device ^ "\n") = Ok known);
  check "padding and an offset" (format "4 2 3 16 16 0 0 11 5 0 5 6 0 0 5 0" = Ok { known with width = 4; height = 2; left = 6; row = 16 });
  check "32 bits" (format "4 2 0 16 32 0 0 16 8 0 8 8 0 0 8 0" = Ok { Mirror.width = 4; height = 2; left = 0; row = 16; bytes = 4; pixels = "bgr0" });
  let refuses says line = check ("a layout: " ^ line) (match format line with Error text -> Str_find.contains text says | Ok _ -> false) in
  List.iter (refuses "has a layout that ./qubix mirror doesn't know")
    [
      "320 170 0 320 8 0 0 0 8 0 0 8 0 0 8 0"; "320 170 0 640 16 0 0 0 5 0 5 6 0 11 5 0"; "320 170 0 640 16 1 0 11 5 0 5 6 0 0 5 0";
      "320 170 0 640 16 0 1 11 5 0 5 6 0 0 5 0"; "320 170 0 640 16 0 0 11 5 1 5 6 0 0 5 0"; "320 170 0 600 16 0 0 11 5 0 5 6 0 0 5 0";
      "320 170 1 640 16 0 0 11 5 0 5 6 0 0 5 0"; "0 0 0 0 16 0 0 11 5 0 5 6 0 0 5 0"; "99999 170 0 199998 16 0 0 11 5 0 5 6 0 0 5 0";
    ];
  List.iter (refuses "in a way that ./qubix mirror doesn't know") [ ""; "320 170"; "a b"; device ^ " 7" ];
  let padded = { known with width = 2; height = 2; left = 2; row = 8 } in
  check "the picture of a frame" (Mirror.picture padded (Bytes.of_string "..abcd....efgh..") = Bytes.of_string "abcdefgh");
  let missing records programs = Mirror.missing ~records ~has:(Fun.flip List.mem programs) in
  let names program = function
    | Some text ->
        String.starts_with ~prefix:(program ^ " isn't on this computer's PATH") text
        && List.for_all (Str_find.contains text) [ "brew install ffmpeg"; "sudo apt install ffmpeg" ]
    | None -> false
  in
  check "nothing is missing" (missing false [ "ffplay" ] = None && missing true [ "ffplay"; "ffmpeg" ] = None);
  check "no window" (names "ffplay" (missing false [ "ffmpeg" ]));
  check "no recorder" (names "ffmpeg" (missing true [ "ffplay" ]));
  check "a recording needs no window" (missing true [ "ffmpeg" ] = None);
  (* The message of adb that opens a program has 4096 bytes on an older device. *)
  check "the program is short" (String.length (Filename.quote Mirror.program) < 3900);

  let own_path = Sys.getenv "PATH" in
  with_stand_ins "mirror" mirror_programs (fun ~at ~put ~run:_ ->
      let path = Sys.getenv "PATH" in
      Unix.putenv "PATH" (at [ "path" ]);
      Unix.putenv "ANDROID_SERIAL" "";
      Fun.protect ~finally:(fun () -> Unix.putenv "PATH" path) @@ fun () ->
      let read name = Files.read (at [ name ]) in
      let is_gone name =
        let pid = int_of_string (String.trim (read name)) in
        (* One that nobody has asked for its end yet, as in a container, still counts as a process. *)
        let has_only_a_name () = match Files.read (Printf.sprintf "/proc/%d/stat" pid) with text -> Str_find.contains text ") Z" | exception Sys_error _ -> false in
        match Unix.kill pid 0 with () -> has_only_a_name () | exception Unix.Unix_error _ -> true
      in
      let started = [ "device"; "adb"; "ffplay"; "ffmpeg" ] in
      let nothing_stays label =
        let deadline = Unix.gettimeofday () +. 4. in
        let there () = List.filter (fun name -> Sys.file_exists (at [ name ]) && not (is_gone name)) started in
        while there () <> [] && Unix.gettimeofday () < deadline do Unix.sleepf 0.02 done;
        check (Printf.sprintf "%s: %s still runs" label (String.concat ", " (there ()))) (there () = [])
      in
      (* What ffmpeg writes, before it gets its name. *)
      let unfinished () = List.filter (String.starts_with ~prefix:"recording-") (Array.to_list (Sys.readdir (at []))) in
      let begin_anew ?(sends = "") ?(plays = "exec cat >/dev/null") ?(records = "for file; do :; done; cat >\"${file#file:}\"; echo frame=0; echo frame=3; echo progress=end") () =
        List.iter (fun name -> Files.remove (at [ name ])) (started @ unfinished () @ [ "window"; "recorder"; "shown"; "serial"; "home.mp4" ]);
        put [ "sends" ] sends;
        put [ "plays" ] plays;
        put [ "records" ] records
      in
      let mirror ?program ?record ?(scale = 3) ?(fps = 30) () = Mirror.run ?program ~cwd:(at []) ~record ~scale ~fps () in
      let is label expected result =
        let text = match result with Ok text -> "ok: " ^ text | Error text -> "error: " ^ text in
        check (Printf.sprintf "%s: %S" label text) (List.for_all (Str_find.contains text) expected);
        nothing_stays label
      in
      (* Rows of 8 bytes: one pixel before the picture of two, and one after it. Each frame comes in two parts. *)
      let heading = "printf 'qubix-mirror 2 2 1 8 16 0 0 11 5 0 5 6 0 0 5 0\\n'\n" in
      let frame = "printf '..abc' || exit; sleep 0.02; printf 'd....efgh..' || exit\n" in
      let forever = heading ^ "while :; do " ^ frame ^ "done" in

      begin_anew ~sends:forever ~plays:"head -c 16 >\"$FAKE/shown\"" ();
      is "the window closes" [ "ok: The mirror has ended." ] (mirror ());
      check "the picture without padding" (read "shown" = "abcdefghabcdefgh");
      List.iter (fun part -> check ("ffplay gets " ^ part) (Str_find.contains (read "window") part))
        [ "-pixel_format rgb565le"; "-video_size 2x2"; "scale=iw*3:ih*3:flags=neighbor"; "-autoexit" ];
      check "nothing is recorded" (not (Sys.file_exists (at [ "ffmpeg" ])));
      check "the device is named" (read "serial" = "one\n");

      begin_anew ~sends:(heading ^ frame ^ frame ^ frame) ();
      is "the device goes" [ "error: The device sends nothing any more."; "Saved " ^ at [ "home.mp4" ] ] (mirror ~record:"home.mp4" ());
      check "the recording has all of it" (read "home.mp4" = "abcdefghabcdefghabcdefgh");
      check "nothing is left beside it" (unfinished () = []);
      check "ffmpeg writes to a file of its own" (Str_find.contains (read "recorder") ("file:" ^ at [ "recording-" ]));

      (* The video has a beginning and an end, and no picture. *)
      let empty_video = "for file; do :; done; cat >/dev/null; echo header >\"${file#file:}\"; echo frame=0; echo progress=end" in
      begin_anew ~sends:(heading ^ frame) ~records:empty_video ();
      is "a video without a picture" [ "error: "; "Nothing was recorded" ] (mirror ~record:"home.mp4" ());
      check "it leaves no file" (unfinished () = [] && not (Sys.file_exists (at [ "home.mp4" ])));
      (* Somebody else makes the file while the mirror starts. *)
      let late = ": >\"$FAKE/home.mp4\"\n" ^ heading ^ frame ^ frame in
      begin_anew ~sends:late ~records:empty_video ();
      is "a file that comes late, and no picture" [ "error: "; "Nothing was recorded" ] (mirror ~record:"home.mp4" ());
      check "the file of somebody else stays" (read "home.mp4" = "" && unfinished () = []);
      begin_anew ~sends:late ();
      is "a file that comes late" [ "error: "; "something else has this name by now. What was recorded is in " ^ at [ "recording-" ] ] (mirror ~record:"home.mp4" ());
      check "both stay" (read "home.mp4" = "" && List.map read (unfinished ()) = [ "abcdefghabcdefgh" ]);

      begin_anew ~sends:(heading ^ frame) ();
      put [ "home.mp4" ] "older";
      is "a file that is there" [ "error: "; "home.mp4 is there already" ] (mirror ~record:"home.mp4" ());
      check "it stays, and nothing starts" (read "home.mp4" = "older" && not (Sys.file_exists (at [ "device" ])));
      is "another kind of file" [ "error: --record needs the name of a file that ends in .mp4" ] (mirror ~record:"home.mov" ());
      is "no folder" [ "error: There is no folder " ] (mirror ~record:"nowhere/home.mp4" ());

      begin_anew ~sends:"printf 'qubix-mirror 2 2 0 8 8 0 0 0 8 0 0 8 0 0 8 0\\n'; exec sleep 2" ();
      is "an unknown layout" [ "error: The screen of the device has a layout" ] (mirror ~record:"home.mp4" ());
      check "no program starts for it" (not (Sys.file_exists (at [ "ffplay" ]) || Sys.file_exists (at [ "ffmpeg" ])));
      begin_anew ~sends:"echo 'sh: 1: python3: not found'; exit 127" ();
      is "no python3 there" [ "error: The device can't send its screen: sh: 1: python3: not found" ] (mirror ());
      begin_anew ();
      is "no answer" [ "error: The device didn't send its screen." ] (mirror ());

      begin_anew ~sends:forever ~records:"exit 1" ();
      is "ffmpeg fails" [ "error: ffmpeg ended with an error."; "Nothing was recorded" ] (mirror ~record:"home.mp4" ());
      check "and leaves no file" (unfinished () = []);
      begin_anew ~sends:forever ~records:"for file; do :; done; head -c 24 >\"${file#file:}\"; echo frame=3; exit 1" ();
      is "ffmpeg fails later" [ "error: ffmpeg ended with an error."; "ffmpeg didn't finish it. What was recorded is in " ] (mirror ~record:"home.mp4" ());
      check "what it wrote stays" (List.map read (unfinished ()) = [ "abcdefghabcdefghabcdefgh" ] && not (Sys.file_exists (at [ "home.mp4" ])));
      begin_anew ~sends:forever ~plays:"exit 1" ();
      is "ffplay fails" [ "error: ffplay ended with an error." ] (mirror ());
      let slowly = heading ^ "for _ in 1 2 3 4 5 6 7 8; do " ^ frame ^ "sleep 0.05; done" in
      begin_anew ~sends:slowly ~plays:"exit 1" ();
      is "ffplay fails, and the recording goes on" [ "error: The device sends nothing any more."; "Saved " ] (mirror ~record:"home.mp4" ());
      check "to its end" (String.length (read "home.mp4") = 64);
      Files.remove (at [ "path"; "ffplay" ]);
      begin_anew ~sends:slowly ();
      is "a recording without ffplay" [ "Saved " ] (mirror ~record:"home.mp4" ());

      (* Ctrl+C reaches the command itself here, and a closed terminal also ffmpeg. *)
      let ends_by label signal ~reaches_ffmpeg =
        begin_anew ~sends:forever ();
        let said = Unix.openfile (at [ "said" ]) [ Unix.O_WRONLY; Unix.O_CREAT; Unix.O_TRUNC; Unix.O_CLOEXEC ] 0o600 in
        let main = Filename.concat (Sys.getcwd ()) "../bin/main.exe" in
        let environment = Array.append (Unix.environment ()) [| "QUBIX_CWD=" ^ at [] |] in
        let pid = Unix.create_process_env main [| main; "mirror"; "--record"; "home.mp4" |] environment Unix.stdin said said in
        Unix.close said;
        let deadline = Unix.gettimeofday () +. 10. in
        let size () = List.fold_left (fun sum name -> sum + (Unix.stat (at [ name ])).st_size) 0 (unfinished ()) in
        while size () < 24 && Unix.gettimeofday () < deadline do Unix.sleepf 0.02 done;
        if reaches_ffmpeg then Unix.kill (int_of_string (String.trim (read "ffmpeg"))) signal;
        Unix.kill pid signal;
        let _, status = Unix.waitpid [] pid in
        check (label ^ ": " ^ read "said") (status = Unix.WEXITED 0 && Str_find.contains (read "said") "The mirror has ended. Saved ");
        nothing_stays label
      in
      ends_by "Ctrl+C" Sys.sigint ~reaches_ffmpeg:false;
      ends_by "a closed terminal" Sys.sighup ~reaches_ffmpeg:true;

      (* The real ffmpeg, where it is there: a recording that ends right after its first picture has that one. *)
      let real name = Printf.sprintf "#!/bin/sh\nPATH=%s; echo $$ >\"$FAKE/%s\"; exec %s \"$@\"\n" (Filename.quote own_path) name name in
      let fakes = Sys.getenv "PATH" in
      Unix.putenv "PATH" own_path;
      let has_ffmpeg = Mirror.is_on_path "ffmpeg" && Mirror.is_on_path "ffprobe" in
      Unix.putenv "PATH" fakes;
      if has_ffmpeg then begin
        let stands_in = Files.read (at [ "path"; "ffmpeg" ]) in
        put ~mode:0o755 [ "path"; "ffmpeg" ] (real "ffmpeg");
        put ~mode:0o755 [ "path"; "ffprobe" ] (real "ffprobe");
        let pictures () =
          let counted = at [ "counted" ] in
          let status = Sys.command (Filename.quote_command "ffprobe" ~stdout:counted [ "-v"; "error"; "-count_frames"; "-show_entries"; "stream=nb_read_frames"; "-of"; "csv=p=0"; at [ "home.mp4" ] ]) in
          if status = 0 then int_of_string_opt (String.trim (Files.read counted)) else None
        in
        (* 16 x 16 pixels, as the encoder needs more than two. *)
        let one = "printf 'qubix-mirror 16 16 0 32 16 0 0 11 5 0 5 6 0 0 5 0\\n'; head -c 512 /dev/zero\n" in
        List.iter
          (fun (label, sends) ->
            begin_anew ~sends ();
            is label [ "Saved " ] (mirror ~record:"home.mp4" ~scale:1 ~fps:1 ());
            check (label ^ ": it has a picture") (match pictures () with Some count -> count >= 1 | None -> false);
            check (label ^ ": and nothing is beside it") (unfinished () = []))
          [ ("one picture", one ^ "sleep 0.4"); ("one picture and nearly a second", one ^ "sleep 0.84") ];
        begin_anew ~sends:"printf 'qubix-mirror 16 16 0 32 16 0 0 11 5 0 5 6 0 0 5 0\\n'; sleep 0.4" ();
        is "no picture" [ "Nothing was recorded" ] (mirror ~record:"home.mp4" ~scale:1 ~fps:1 ());
        check "and no file" (unfinished () = [] && not (Sys.file_exists (at [ "home.mp4" ])));
        put ~mode:0o755 [ "path"; "ffmpeg" ] stands_in
      end;

      (* The real program, with a file for the screen and a stand-in for what Linux says about it. *)
      Files.remove (at [ "path"; "python3" ]);
      Unix.putenv "PATH" path;
      if Mirror.is_on_path "python3" then begin
        let described =
          {|def ioctl(fb, number, buffer):
    if number == 0x4600:
        return struct.pack("40I", 2, 2, 3, 3, 1, 1, 16, 0, 11, 5, 0, 5, 6, 0, 0, 5, 0, *[0] * 23)
    return struct.pack("16sLIIIIHHHI", b"stand-in", 0, 24, 0, 0, 2, 0, 0, 0, 8).ljust(80, b"\0")|}
        in
        let program =
          Commands.replace_all [ ("from fcntl import ioctl", described); ("/dev/fb0", at [ "fb0" ]); ("5000", "300") ] Mirror.program
        in
        put [ "fb0" ] "--------..abcd....efgh..";
        begin_anew ();
        (* The screen stands still, and one frame comes each second. *)
        put ~mode:0o755 [ "path"; "ffplay" ] "#!/bin/sh\necho $$ >\"$FAKE/ffplay\"; exec head -c 16 >\"$FAKE/shown\"\n";
        let start = Unix.gettimeofday () in
        is "the real program" [ "ok: The mirror has ended." ] (mirror ~program ());
        let took = Unix.gettimeofday () -. start in
        check "its frames" (read "shown" = "abcdefghabcdefgh");
        check (Printf.sprintf "a still screen sends little: %g s" took) (took > 0.9);
        Sys.remove (at [ "fb0" ]);
        begin_anew ();
        is "no screen there" [ "error: The device can't send its screen: "; "No such file" ] (mirror ~program ());
        (* Nobody takes what it sends, and nobody says so, as after a pulled cable. *)
        put [ "fb0" ] (String.make 24 '-');
        let from, into = Unix.pipe ~cloexec:true () in
        let much = Commands.replace_all [ ("size = row * v[1]", "size = 24; send(bytes(10**6))") ] program in
        let child = Mirror.start [ "python3"; "-c"; much; "30" ] ~input:Unix.stdin ~output:into in
        Unix.close into;
        Mirror.finish child ~patience:10.;
        check "it ends when nobody takes its frames" (child.status = Some (Unix.WEXITED 0));
        Unix.close from
      end)

(* The display goes black and its light off before the device is off, and both stay for a restart. *)
let dark_when_off () =
  with_stand_ins "dark" [] (fun ~at ~put ~run ->
      Unix.putenv "QUBIX_LIGHTS" (at [ "lights" ]);
      Unix.putenv "QUBIX_SCREEN" (at [ "screen" ]);
      Unix.putenv "QUBIX_LIGHT_PIN" (at [ "pin" ]);
      (* The brightness at that moment shows which one came first. *)
      put [ "pin" ] {|echo "$1 $(cat "$QUBIX_LIGHTS/backlight/brightness")" > "$FAKE/set"|};
      let script = Filename.concat (repository ()) "packaging/dark-when-off" in
      let after verb =
        put [ "lights"; "backlight"; "brightness" ] "75\n";
        put [ "screen" ] "picture";
        let said, status = run script [ verb ] in
        check (verb ^ " says nothing") (said = "" && status = 0);
        (Files.read (at [ "lights"; "backlight"; "brightness" ]), Files.read (at [ "screen" ]), Files.read (at [ "set" ]))
      in
      let is_dark (light, picture, pin) = light = "0\n" && pin = "low 75\n" && String.length picture >= 320 * 170 * 2 && String.for_all (( = ) '\000') picture in
      check "turning off is dark" (is_dark (after "poweroff") && is_dark (after "halt"));
      check "a restart stays lit" (after "reboot" = ("75\n", "picture", "high 75\n") && after "kexec" = ("75\n", "picture", "high 75\n"));
      (* A pin that can't be set keeps nothing else from happening. *)
      put [ "pin" ] {|echo "$1 $(cat "$QUBIX_LIGHTS/backlight/brightness")" > "$FAKE/set"; echo "no chip" >&2; exit 9|};
      check "without the pin the rest is dark" (is_dark (after "poweroff"));
      Files.remove (at [ "lights" ]);
      Files.remove (at [ "screen" ]);
      Files.remove (at [ "pin" ]);
      check "a device without a light or a display" (run script [ "poweroff" ] = ("", 0));
      check "a display that isn't there is not made" (not (Sys.file_exists (at [ "screen" ]))))

(* The settings of Wi-Fi's firmware, in a scratch folder in place of the system. *)
let firmware () =
  let packaging = Filename.concat (repository ()) "packaging" in
  check "dpkg says when the firmware changes" (Str_find.contains (Files.read (Filename.concat packaging "triggers")) "\ninterest-noawait /usr/lib/firmware\n");
  with_stand_ins "firmware" [ ("runuser", "exit 1") ] (fun ~at ~put ~run ->
      Unix.putenv "DPKG_ROOT" (at []);
      let folder = [ "usr"; "lib"; "firmware" ] and name = "brcmfmac43439-sdio.raspberrypi,0-compute-module.txt" in
      let given = folder @ [ "brcm"; name ] and ours = folder @ [ "updates"; "brcm"; name ] in
      let script name arguments = fst (run (Filename.concat packaging name) arguments) in
      let triggered () = script "postinst" [ "triggered"; "/usr/lib/firmware" ] in
      let has text = Str_find.contains (Files.read (at ours)) text in
      let restart = "Restart the device once" in
      put given "power=1\nbtc_mode=0\nbtc_params1=1\n";
      check "installing writes it" (Str_find.contains (script "postinst" [ "configure"; "" ]) restart);
      check "with turns" (has "power=1\nbtc_mode=1\n" && not (has "btc_mode=0"));
      check "again it says nothing" (triggered () = "");
      put given "power=2\nbtc_mode=0\n";
      check "an update of the firmware" (Str_find.contains (triggered ()) restart && has "power=2\n" && not (has "power=1"));
      check "nothing else is there" (Sys.readdir (at (folder @ [ "updates"; "brcm" ])) = [| name |]);
      put ours (Files.read (at ours) ^ "mine=1\n");
      put given "power=3\nbtc_mode=0\n";
      check "a change by hand stays" (Str_find.contains (triggered ()) "Someone changed" && has "power=2\n" && has "mine=1\n");
      check "also after removing" (Str_find.contains (script "postrm" [ "remove" ]) "Someone changed" && has "mine=1\n");
      put ours "# By qubix-os: an older version wrote this.\npower=0\n";
      ignore (triggered ());
      check "a file of an older version" (has "power=3\n");
      ignore (script "postrm" [ "remove" ]);
      put ours "# By qubix-os: the file of the same name in ../../brcm, with turns for Bluetooth.\npower=0\nbtc_mode=1\n";
      ignore (script "postrm" [ "remove" ]);
      check "removing takes that one away too" (not (Sys.file_exists (at ours)));
      ignore (triggered ());
      (* Someone wrote into the two lines at the top, or damaged them. With and without a changed setting it isn't ours to replace. *)
      let first, checksum, rest =
        match String.split_on_char '\n' (Files.read (at ours)) with first :: checksum :: rest -> (first, checksum, rest) | _ -> failwith "the file is short"
      in
      let text lines = String.concat "\n" lines in
      List.iter
        (fun (what, lines) ->
          List.iter
            (fun changed ->
              let mine = text lines ^ changed in
              List.iter
                (fun (now, name, arguments) ->
                  put given now;
                  put ours mine;
                  check (Printf.sprintf "%s: %s %s" what name (String.concat " " arguments)) (Str_find.contains (script name arguments) "Someone changed" && Files.read (at ours) = mine))
                [ ("power=8\nbtc_mode=0\n", "postinst", [ "triggered"; "/usr/lib/firmware" ]); ("power=8\nbtc_mode=0\n", "postinst", [ "configure"; "0.1.0" ]);
                  ("power=8\nbtc_mode=1\n", "postinst", [ "triggered"; "/usr/lib/firmware" ]); ("power=8\n", "postrm", [ "remove" ]) ])
            [ ""; "mine=1\n" ])
        [ ("a note above", "# My own." :: first :: checksum :: rest); ("an empty line above", "" :: first :: checksum :: rest); ("a note between", first :: "# My own." :: checksum :: rest);
          ("the lines swapped", checksum :: first :: rest); ("a checksum at the end", (first :: rest) @ [ checksum; "" ]); ("a short checksum", first :: String.sub checksum 0 20 :: rest);
          ("no checksum in its line", first :: "# Checksum:" :: rest); ("a checksum without its name", first :: ("# " ^ String.sub checksum 12 64) :: rest) ];
      Sys.remove (at ours);
      put given "power=4\nbtc_mode=0\n";
      ignore (triggered ());
      put given "power=4\nbtc_mode=1\n";
      check "firmware with turns of its own" (Str_find.contains (triggered ()) restart && not (Sys.file_exists (at ours)));
      put ours "power=9\n";
      put given "power=5\nbtc_mode=0\n";
      ignore (triggered ());
      ignore (script "postrm" [ "remove" ]);
      check "a file of somebody else stays" (Files.read (at ours) = "power=9\n");
      Sys.remove (at ours);
      ignore (triggered ());
      ignore (script "postrm" [ "remove" ]);
      check "removing takes it away" (not (Sys.file_exists (at (folder @ [ "updates" ]))));
      Unix.putenv "DPKG_ROOT" "")

(* The larger Chinese dictionary. The archive is a folder, which the stand-in for unzip reads. *)
let rime_ice () =
  let programs =
    [
      ( "unzip",
        {|[ -e "$FAKE/disk-full" ] && [ "$1" = -q ] && exit 50
if [ "$1" = -tqq ]; then [ ! -e "$2/damaged" ]; exit; fi
from=$2; shift 2; status=0
while [ "$1" != -d ]; do
  found=no
  for file in $(cd "$from" && ls -d $1 2>/dev/null); do found=yes; mkdir -p "$FAKE/out/$(dirname "$file")"; cp -R "$from/$file" "$FAKE/out/$file"; done
  [ $found = yes ] || status=11
  shift
done
cp -R "$FAKE/out/." "$2"; rm -rf "$FAKE/out"; exit $status|} );
      ("flock", {|[ ! -e "$FAKE/busy" ]|});
      ("pkill", "exit 0");
      (* As when a file or a folder can't be read, which root can always do. *)
      ("grep", {|case "$*" in *rime-ice.files*) [ ! -e "$FAKE/no-list" ] || exit 2 ;; esac; for grep in /usr/bin/grep /bin/grep; do [ ! -x $grep ] || exec $grep "$@"; done|});
      ("find", {|/usr/bin/find "$@"; case "$(pwd)" in *rime-ice.work*) ;; *) [ ! -e "$FAKE/no-folder" ] ;; esac|});
      ("qubix-pinyin", {|cat "$XDG_DATA_HOME/qubix/rime/build/rime_ice.table.bin" | grep -q works && echo "26 of 30 are right."|});
      ( "mv",
        {|if [ -e "$FAKE/moves" ]; then
  left=$(cat "$FAKE/moves"); if [ "$left" = 0 ]; then rm "$FAKE/moves"; [ ! -e "$FAKE/power-off" ] || kill -KILL $PPID; exit 1; fi
  echo $((left - 1)) >"$FAKE/moves"
fi
exec /bin/mv "$@"|} );
    ]
  in
  with_stand_ins "rime" programs (fun ~at ~put ~run ->
      let script = Files.read (Filename.concat (repository ()) "packaging/rime-ice") in
      put [ "rime-ice" ] (Commands.replace_all [ ("/usr/lib/qubix/qubix-pinyin", "qubix-pinyin") ] script);
      Unix.putenv "XDG_DATA_HOME" (at [ "data" ]);
      let folder = [ "data"; "qubix"; "rime" ] in
      let archive name version =
        List.iter
          (fun (path, text) -> put ([ name ] @ String.split_on_char '/' path) text)
          [
            ("build/default.yaml", version); ("build/rime_ice.schema.yaml", version); ("build/rime_ice.table.bin", "works " ^ version);
            ("build/melt_eng.table.bin", version); ("lua/date.lua", version); ("lua/" ^ version ^ ".lua", version); ("opencc/emoji.json", version);
            ("en_dicts/cn_en.txt", version); ("LICENSE", version); ("custom_phrase.txt", "phrases of " ^ version);
          ]
      in
      archive "one" "1";
      archive "two" "2";
      let ice arguments = run (at [ "rime-ice" ]) arguments in
      let install name = ice [ "install"; at [ name ] ] in
      let is label expected (text, _) = check (Printf.sprintf "%s: %S" label text) (Str_find.contains text expected) in
      let read path = if Sys.file_exists (at (folder @ path)) then Files.read (at (folder @ path)) else "nothing" in
      let version label expected =
        List.iter
          (fun path -> check (Printf.sprintf "%s: %s" label (String.concat "/" path)) (read path = expected))
          [ [ "build"; "default.yaml" ]; [ "build"; "rime_ice.schema.yaml" ]; [ "lua"; "date.lua" ]; [ "opencc"; "emoji.json" ]; [ "en_dicts"; "cn_en.txt" ]; [ "LICENSE" ] ];
        check (label ^ ": nothing is left") (List.sort compare (Array.to_list (Sys.readdir (at [ "data"; "qubix" ]))) = [ "rime"; "rime-ice.lock" ])
      in
      put (folder @ [ "rime_ice.userdb"; "learned" ]) "words";
      put (folder @ [ "opencc"; "mine.json" ]) "mine";
      is "install" "Rime-ice is in use now." (install "one");
      version "the first" "1";
      check "its phrases" (read [ "custom_phrase.txt" ] = "phrases of 1");
      put (folder @ [ "lua"; "mine.lua" ]) "mine";
      put (folder @ [ "lua"; " with spaces " ]) "mine";
      put (folder @ [ "custom_phrase.txt" ]) "my phrases";
      is "an update" "Rime-ice is in use now." (install "two");
      version "the second" "2";
      check "a file that only the first had" (read [ "lua"; "1.lua" ] = "nothing" && read [ "lua"; "2.lua" ] = "2");
      let stays label = check label (read [ "lua"; "mine.lua" ] = "mine" && read [ "lua"; " with spaces " ] = "mine" && read [ "opencc"; "mine.json" ] = "mine" && read [ "custom_phrase.txt" ] = "my phrases" && read [ "rime_ice.userdb"; "learned" ] = "words") in
      stays "what the user added stays";

      (* Whatever goes wrong, the second one stays. *)
      let fails label expected =
        is label expected (install "one");
        version label "2";
        stays label
      in
      put [ "one"; "damaged" ] "";
      fails "a damaged file" "This file is damaged";
      Sys.remove (at [ "one"; "damaged" ]);
      put [ "disk-full" ] "";
      fails "a full disk" "The disk may be full. Nothing has changed.";
      Sys.remove (at [ "disk-full" ]);
      put [ "busy" ] "";
      fails "two at once" "Another qubix rime-ice is at work.";
      Sys.remove (at [ "busy" ]);
      List.iter
        (fun what ->
          put [ what ] "";
          fails what "it isn't clear which of them you added. Nothing has changed.";
          let said, status = ice [ "remove" ] in
          check (what ^ " when removing") (status = 1 && Str_find.contains said "it isn't clear which of them you added");
          version (what ^ " after removing") "2";
          stays (what ^ ": what the user added");
          Sys.remove (at [ what ]))
        [ "no-list"; "no-folder" ];
      put [ "one"; "build"; "rime_ice.table.bin" ] "broken";
      fails "a dictionary that Rime can't read" "Rime can't read this dictionary.";
      Files.remove (at [ "one"; "lua" ]);
      fails "an archive without a part" "no complete, ready-made Rime-ice";
      archive "one" "1";
      for move = 0 to 12 do
        put [ "moves" ] (string_of_int move);
        fails (Printf.sprintf "move %d fails" move) "so the one from before is back."
      done;
      Files.remove (at [ "moves" ]);
      (* The power goes at each of the moves. The next command repairs it. *)
      put [ "power-off" ] "";
      for move = 0 to 12 do
        put [ "moves" ] (string_of_int move);
        ignore (install "one");
        if Sys.file_exists (at [ "data"; "qubix"; "rime-ice.old" ]) then is "the status tells it" "was interrupted" (ice [ "status" ]);
        ignore (ice [ "install"; at [ "nothing" ] ]);
        version (Printf.sprintf "the power goes at move %d" move) "2";
        stays "and what the user added"
      done;
      (* It goes again while the old one moves back. The second time also with the empty mark of an older version. *)
      List.iter
        (fun (move, empty) ->
          List.iter (fun back ->
            put [ "moves" ] (string_of_int move);
            ignore (install "one");
            put [ "moves" ] (string_of_int back);
            ignore (ice [ "remove" ]);
            check "it is interrupted" (Sys.file_exists (at [ "data"; "qubix"; "rime-ice.old" ]) && not (Sys.file_exists (at [ "moves" ])));
            let mark = [ "data"; "qubix"; "rime-ice.old"; "moved-out" ] in
            if empty && Sys.file_exists (at mark) then put mark "";
            ignore (ice [ "install"; at [ "nothing" ] ]);
            let label = Printf.sprintf "the power goes at move %d, and at move %d back" move back in
            version label "2";
            stays (label ^ ": what the user added"))
            [ 0; 1; 5 ])
        [ (9, false); (12, false); (9, true) ];
      (* Something new at the place of a part that waits: neither goes. *)
      put [ "moves" ] "1";
      ignore (install "one");
      put (folder @ [ "build"; "mine" ]) "mine";
      is "a folder in the way" "Its files wait in " (ice [ "remove" ]);
      check "both are there" (read [ "build"; "mine" ] = "mine" && Sys.file_exists (at [ "data"; "qubix"; "rime-ice.old"; "build"; "default.yaml" ]));
      Files.remove (at (folder @ [ "build" ]));
      ignore (ice [ "install"; at [ "nothing" ] ]);
      version "it is moved away" "2";
      (* A list that was cut would give files of the dictionary to the user, and then the user's to the dictionary. *)
      let list = at (folder @ [ "rime-ice.files" ]) in
      let whole = Files.read list in
      let lines = String.split_on_char '\n' (String.trim whole) in
      let of_older = String.concat "\n" (List.filter (fun line -> line.[0] <> '#') lines) ^ "\n" in
      check "the list says how long it is" (List.nth lines (List.length lines - 1) = Printf.sprintf "# These are all %d files." (List.length lines - 1));
      let without_schema text = Commands.replace_all [ ("build/rime_ice.schema.yaml\n", "") ] text in
      List.iter
        (fun (what, text) ->
          Files.write list text;
          List.iter
            (fun arguments ->
              let label = Printf.sprintf "%s, %s" what (List.hd arguments) in
              let said, status = ice arguments in
              check (Printf.sprintf "%s: %S" label said) (status = 1 && Str_find.contains said "rime-ice.files" && Str_find.contains said "is damaged" && Str_find.contains said "Nothing has changed.");
              version label "2";
              stays label;
              check (label ^ ": the list stays") (Files.read list = text))
            [ [ "remove" ]; [ "remove" ]; [ "install"; at [ "one" ] ] ])
        [
          ("an empty list", ""); ("a list without its end", String.sub whole 0 (String.length whole / 2)); ("a list without the schema", without_schema whole);
          ("an older list without the schema", without_schema of_older); ("an older list without its end", String.sub of_older 0 (String.length of_older - 4));
        ];
      with_pipes "Rime-ice" [ list ] (fun () -> is "a pipe as the list" "it isn't clear which of them you added" (ice [ "remove" ]));
      Sys.remove list;
      Files.write list whole;
      let mark = [ "data"; "qubix"; "rime-ice.old"; "moved-out" ] in
      with_pipes "an interrupted change" [ at mark ] (fun () -> is "a pipe as the mark" "Its files wait in " (ice [ "remove" ]));
      Files.remove (at [ "data"; "qubix"; "rime-ice.old" ]);
      let lock = at [ "data"; "qubix"; "rime-ice.lock" ] in
      with_pipes "two at once" [ lock ] (fun () -> is "a pipe as the lock" "is no ordinary file." (ice [ "remove" ]));
      Sys.remove lock;
      with_pipes "a dictionary" [ at [ "feed" ] ] (fun () -> is "a pipe as the dictionary" "or it can't be read" (ice [ "install"; at [ "feed" ] ]));
      version "nothing has changed" "2";
      Sys.remove list;
      Unix.symlink "nowhere" list;
      is "a list that leads nowhere" "it isn't clear which of them you added" (ice [ "remove" ]);
      stays "and the user's files stay";
      Sys.remove list;
      (* Rime-ice has a folder where the user has a file, and the other way round. *)
      Files.write list of_older;
      put [ "one"; "lua"; "completion"; "words.lua" ] "1";
      put (folder @ [ "lua"; "completion" ]) "mine";
      fails "a folder in the place of a file" "in the place of your file lua/completion";
      check "the file is where it was" (read [ "lua"; "completion" ] = "mine");
      Sys.remove (at (folder @ [ "lua"; "completion" ]));
      Files.remove (at [ "one"; "lua"; "completion" ]);
      put [ "one"; "lua"; "extra" ] "1";
      put (folder @ [ "lua"; "extra"; "deep"; "mine.lua" ]) "mine";
      fails "a file in the place of a folder" "in the place of your file lua/extra/deep/mine.lua";
      check "the folder is where it was" (read [ "lua"; "extra"; "deep"; "mine.lua" ] = "mine");
      Files.remove (at (folder @ [ "lua"; "extra" ]));
      Sys.remove (at [ "one"; "lua"; "extra" ]);
      (* A whole list of an older version is as good. *)
      is "an update with an older list" "Rime-ice is in use now." (install "one");
      version "after the older list" "1";
      stays "after the older list";
      is "back to the second" "Rime-ice is in use now." (install "two");
      is "remove" "Rime-ice is gone." (ice [ "remove" ]);
      check "it is gone" (read [ "build"; "default.yaml" ] = "nothing" && read [ "LICENSE" ] = "nothing" && read [ "lua"; "2.lua" ] = "nothing");
      stays "what the user added is still there";
      is "remove again" "Rime-ice isn't installed." (ice [ "remove" ]);
      Unix.putenv "XDG_DATA_HOME" "")

(* The kit's build calls cargo for an app in Rust, here a stand-in that writes what it was told into the library. The library
   that Zig would link has to be the one of this build, whatever the settings of the user say, and those have to stay. *)
let rust_libraries () =
  let root = repository () in
  List.iter
    (fun folder ->
      let text = Files.read (Filename.concat root (folder ^ "/build.zig")) in
      check (folder ^ " links its Rust code as the kit does") (Str_find.contains text "linkRustLibrary(b, kit, " && not (Str_find.contains text "\"cargo\"")))
    [ "templates/rust"; "templates/starter/rust"; "apps/arcade"; "apps/christmas-tree" ];
  (* Dune's folder can be set from outside too. *)
  List.iter
    (fun folder -> check (folder ^ " links what dune has just built") (Str_find.contains (Files.read (Filename.concat root (folder ^ "/build.zig"))) {|"DUNE_BUILD_DIR", "_build"|}))
    [ "templates/ocaml"; "templates/starter/ocaml" ];
  let build =
    {|const std = @import("std");
pub fn build(b: *std.Build) void {
    const program = b.addExecutable(.{ .name = "app", .root_module = b.createModule(.{ .root_source_file = b.path("build.zig"), .target = b.graph.host }) });
    @import("kit").linkRustLibrary(b, b.dependency("kit", .{}), program, .{ .name = "app", .target = b.option([]const u8, "rust", "The target") });
    const library = b.addInstallFile(program.root_module.link_objects.items[0].static_path, "library");
    for (program.step.dependencies.items) |step| library.step.dependOn(step);
    b.getInstallStep().dependOn(&library.step);
}
|}
  in
  let cargo =
    {|[ "$1" = locate-project ] && exit "${REFUSES:-0}"
folder=${CARGO_TARGET_DIR:-target} target=$CARGO_BUILD_TARGET
while [ $# -gt 0 ]; do
  case $1 in --target-dir) folder=$2 ;; --target) target=$2 ;; --config) setting=$2 ;; esac
  shift
done
mkdir -p "$folder/$target/release"
echo "$SOURCE $CARGO_ENCODED_RUSTFLAGS|$RUSTFLAGS|$CARGO_BUILD_RUSTFLAGS|$CARGO_TARGET_HERE_NOW_RUSTFLAGS|$setting" >"$folder/$target/release/libapp.a"|}
  in
  let rustc = {|case $1 in -vV) printf 'host: here-now\ncommit-hash: 12ab\n' ;; *) echo "${SYSROOT:-/opt/rust}" ;; esac|} in
  let own_path = Sys.getenv "PATH" in
  with_stand_ins "rust" [ ("cargo", cargo); ("rustc", rustc) ] (fun ~at ~put ~run:_ ->
      Unix.putenv "PATH" (at [ "path" ] ^ ":" ^ own_path);
      check "an app in Rust" (Result.is_ok (Commands.create ~root ~cwd:(at []) ~language:"rust" ~catalogue:false "./app"));
      put [ "app"; "build.zig" ] build;
      let library arguments environment =
        let unset = List.concat_map (fun name -> [ "-u"; name ]) [ "CARGO_TARGET_DIR"; "CARGO_BUILD_TARGET"; "CARGO_ENCODED_RUSTFLAGS"; "RUSTFLAGS"; "CARGO_BUILD_RUSTFLAGS"; "CARGO_TARGET_HERE_NOW_RUSTFLAGS" ] in
        let command = Filename.quote_command "env" ~stdout:(at [ "said" ]) ~stderr:(at [ "said" ]) (unset @ environment @ [ "zig"; "build" ] @ arguments) in
        let status = Sys.command ("cd " ^ Filename.quote (at [ "app" ]) ^ " && " ^ command) in
        check ("zig build: " ^ Files.read (at [ "said" ])) (status = 0);
        let text = String.trim (Files.read (at [ "app"; "zig-out"; "library" ])) in
        Sys.remove (at [ "app"; "zig-out"; "library" ]);
        text
      in
      let elsewhere = [ "CARGO_TARGET_DIR=" ^ at [ "elsewhere" ]; "CARGO_BUILD_TARGET=other" ] in
      List.iter
        (fun arguments ->
          check "the first library" (String.starts_with ~prefix:"first " (library arguments [ "SOURCE=first" ]));
          check "never the library of an earlier build" (String.starts_with ~prefix:"second " (library arguments ("SOURCE=second" :: elsewhere))))
        [ []; [ "-Drust=device" ] ];
      (* The flags of the user stay, and those of the build go where cargo reads them too. *)
      let flags rust = [ "--remap-path-prefix=" ^ root ^ "="; "--remap-path-prefix=" ^ rust ^ "/lib/rustlib/src/rust=/rustc/12ab" ] in
      let is label expected environment =
        let found = library [] ("SOURCE=a" :: environment) in
        check ("flags for rustc: " ^ label ^ ": " ^ found) (found = "a " ^ String.concat "|" expected)
      in
      let encoded rust = String.concat "\x1f" ("--cfg" :: "mine" :: flags rust) in
      let everywhere rust sysroot =
        is "RUSTFLAGS" [ encoded rust; "--cfg mine"; ""; ""; "" ] ("RUSTFLAGS=--cfg mine" :: sysroot);
        is "encoded" [ encoded rust; "--cfg other"; ""; ""; "" ] ("CARGO_ENCODED_RUSTFLAGS=--cfg\x1fmine" :: "RUSTFLAGS=--cfg other" :: sysroot)
      in
      everywhere "/opt/rust" [];
      everywhere "/opt/my rust" [ "SYSROOT=/opt/my rust" ];
      let of_build = "CARGO_BUILD_RUSTFLAGS=--cfg mine" and of_target = "CARGO_TARGET_HERE_NOW_RUSTFLAGS=--cfg mine" in
      let short = String.concat " " (flags "/opt/rust") in
      if not (String.contains root ' ') then begin
        is "none of the user" [ ""; ""; short; ""; "" ] [];
        is "of cargo's settings" [ ""; ""; "--cfg mine " ^ short; ""; "" ] [ of_build ];
        (* With these cargo doesn't look at the ones for all targets. *)
        is "of the target" [ ""; ""; ""; "--cfg mine " ^ short; "" ] [ of_target ]
      end;
      (* Spaces separate the flags of these variables, so a flag with a space goes into a list of settings. *)
      let spaced = "SYSROOT=/opt/my rust" in
      let list = "[" ^ String.concat "," (List.map (fun flag -> "\"" ^ flag ^ "\"") (flags "/opt/my rust")) ^ "]" in
      is "a space, none of the user" [ ""; ""; ""; ""; "build.rustflags=" ^ list ] [ spaced ];
      is "a space, of cargo's settings" [ ""; ""; "--cfg mine"; ""; "build.rustflags=" ^ list ] [ of_build; spaced ];
      is "a space, of the target" [ ""; ""; ""; "--cfg mine"; "target.\"here-now\".rustflags=" ^ list ] [ of_target; spaced ];
      (* Cargo can't add a list to the text in a file of settings. The build goes on without it. *)
      is "a space, and settings that are a text" [ ""; ""; "--cfg mine"; ""; "" ] [ of_build; spaced; "REFUSES=101" ])

let () =
  (* As in the command itself: an app that has ended is a result. *)
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  names ();
  conf ();
  long_conf ();
  checksum ();
  manifest ();
  kit_paths ();
  package ();
  names_of_system ();
  demos ();
  command_line ();
  folders ();
  guide_with_spaces ();
  if not Sys.win32 then commands_and_links_with_odd_paths ();
  new_apps ();
  new_apps_in_apps ();
  new_apps_with_odd_paths ();
  sample_rules ();
  List.iter
    (fun page -> samples ("2-making-apps/" ^ page))
    [ "02-your-first-app.md"; "03-screens.md"; "04-files-hardware-and-tests.md"; "07-how-an-app-works.md"; "12-cpp-rust-and-ocaml.md" ];
  slugs ();
  documents_with_an_own_app ();
  documents ();
  reference ();
  guide ();
  device ();
  emulator_apps ();
  shelf ();
  debian ();
  browser_pages ();
  passwordless ();
  if not Sys.win32 then light_pin ();
  if not Sys.win32 then dark_when_off ();
  shared_functions ();
  if not Sys.win32 then launchers ();
  if not Sys.win32 then service ();
  if not Sys.win32 then maintainers ();
  if not Sys.win32 then rust_libraries ();
  if not Sys.win32 then comparing ();
  if not Sys.win32 then mirroring ();
  (* The stand-ins are shell scripts. *)
  if not Sys.win32 then begin
    device_apps ();
    handoff ();
    sessions ();
    firmware ();
    rime_ice ()
  end;
  print_endline "All tests of ./qubix passed."
