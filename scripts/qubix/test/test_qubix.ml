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

let () =
  names ();
  conf ();
  checksum ();
  manifest ();
  package ();
  folders ();
  print_endline "qubix: all tests passed"
