(* Tests for the ./qubix command: names, app.conf, paths and Zig manifests. *)

open Qubix

let check label condition = if not condition then failwith ("failed: " ^ label)

let names () =
  List.iter (fun name -> check name (App.valid_name name)) [ "pixel-pet"; "tree"; "app2" ];
  List.iter (fun name -> check name (not (App.valid_name name))) [ ""; "Pixel"; "2app"; "pet-"; "a b"; "pet_go" ];
  check "identifier" (App.identifier "pixel-pet" = "pixel_pet")

let conf () =
  match App.parse_conf "# comment\nname = tree\nlanguage = zig\n" with
  | Ok conf -> check "conf" (conf.name = "tree" && conf.language = "zig" && conf.icon = "icon.txt")
  | Error _ -> failwith "conf"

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
  check "no kit" (Result.is_error (Zig.kit_paths ~template_kit:"../../kit" ~kit:"../k" ~path:"Cargo.toml" "[package]\n"))

let package () =
  check "package name" (Zig.package_name ".{\n    .name = .pixel_pet,\n" = Some "pixel_pet");
  check "no name" (Zig.package_name ".{}" = None)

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
              let kit = Files.relative ~from:folder (Filename.concat root "kit") in
              check (label ^ " manifest") (names folder "build.zig.zon" (Printf.sprintf ".kit = .{ .path = %S }," kit));
              check (label ^ " name") (names folder "app.conf" ("name = " ^ label));
              if language = "rust" then check (label ^ " crate") (names folder "Cargo.toml" (kit ^ "/bindings/rust\""));
              if language = "ocaml" then
                check (label ^ " dune") (names folder "qubix/dune" ("=../" ^ kit ^ "}/bindings") && names folder "test/dune" ("=../" ^ kit ^ "}/bindings")))
        [ false; true ])
    [ ("zig", "src/demos.zig"); ("cpp", "src/demos.cpp"); ("rust", "src/demos.rs"); ("ocaml", "src/demos.ml") ];
  Files.remove base

let device () =
  check "where" (Device.parse_where "pi /home/pi\n" = Ok ("pi", "/home/pi"));
  check "where error" (Result.is_error (Device.parse_where "sh: runuser: not found"));
  check "frame" (Result.is_ok (Device.screenshot_png (String.make Device.frame_size '\000')));
  check "ctrl+c" (Device.parse_press "ctrl+c" = Ok { Device.keys = [ 29; 46 ]; hold_ms = 30 });
  check "hold" (Device.parse_press "esc:800" = Ok { Device.keys = [ 1 ]; hold_ms = 800 });
  check "slash" (Device.parse_press "/" = Ok { Device.keys = [ 92 ]; hold_ms = 30 });
  check "plus" (Device.parse_press "+" = Ok { Device.keys = [ 72 ]; hold_ms = 30 });
  check "capital" (Device.parse_press "A" = Ok { Device.keys = [ 42; 30 ]; hold_ms = 30 });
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

let () =
  names ();
  conf ();
  checksum ();
  manifest ();
  kit_paths ();
  package ();
  folders ();
  new_apps ();
  device ();
  print_endline "qubix: all tests passed"
