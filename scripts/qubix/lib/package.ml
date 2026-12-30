(* ./qubix package: builds Qubix OS for the device and packs it as a Debian package. *)

let ( let* ) = Result.bind

let name = "qubix-os"
let architecture = "arm64"

(* The version in the text of the file VERSION, from which every other place has it: see scripts/version.py. *)
let version_of text =
  let version = String.trim text in
  let is_number part = part <> "" && String.for_all (function '0' .. '9' -> true | _ -> false) part in
  match String.split_on_char '.' version with
  | [ major; minor; patch ] when List.for_all is_number [ major; minor; patch ] -> Ok version
  | _ -> Error "VERSION has to have three numbers with points between them, such as 0.1.0."

(* The binary form of an armoured OpenPGP key, which apt reads from a .gpg file. The armour is base64 after an empty line, and the
   line that starts with = is only its checksum. *)
let dearmored text =
  let value = function
    | 'A' .. 'Z' as letter -> Some (Char.code letter - 65)
    | 'a' .. 'z' as letter -> Some (Char.code letter - 71)
    | '0' .. '9' as digit -> Some (Char.code digit + 4)
    | '+' -> Some 62
    | '/' -> Some 63
    | _ -> None
  in
  let rec after_headers = function [] -> [] | "" :: rest -> rest | _ :: rest -> after_headers rest in
  let is_data line = line <> "" && line.[0] <> '=' && line.[0] <> '-' in
  let lines = List.map String.trim (String.split_on_char '\n' text) in
  let bytes = Buffer.create (String.length text) in
  let bits = ref 0 and count = ref 0 in
  let add letter =
    match value letter with
    | None -> ()
    | Some six ->
        bits := ((!bits lsl 6) lor six) land 0xffff;
        count := !count + 6;
        if !count >= 8 then begin
          count := !count - 8;
          Buffer.add_char bytes (Char.chr ((!bits lsr !count) land 0xff))
        end
  in
  List.iter (String.iter add) (List.filter is_data (after_headers lines));
  Buffer.contents bytes

(* The colour of the cube at a point, in parts of its edge from the corner nearest to us, or nothing beside it. *)
let cube_at x y =
  (* Where the edges go on the screen, seen from the angle that the cube of the lock screen has. *)
  let right = (0.707, -0.388) and left = (-0.707, -0.388) and down = (0., 0.836) in
  (* The colours of the default theme: name, highlight and main, and tile between the stickers. *)
  let faces = [ (right, left, (0xcf, 0xda, 0xe2)); (left, down, (0xff, 0x7e, 0x30)); (right, down, (0x56, 0x72, 0x8b)) ] in
  let face ((ux, uy), (vx, vy), sticker) =
    let area = (ux *. vy) -. (uy *. vx) in
    let along = ((x *. vy) -. (y *. vx)) /. area and across = ((ux *. y) -. (uy *. x)) /. area in
    if along < 0. || along > 1. || across < 0. || across > 1. then None
    else
      (* How far the point is into the round corner of its sticker, whose middle is at 0. *)
      let into part = Float.max 0. (Float.abs (Float.rem (part *. 3.) 1. -. 0.5) -. 0.3) in
      Some (if Float.hypot (into along) (into across) <= 0.13 then sticker else (0x18, 0x20, 0x29))
  in
  List.find_map face faces

(* The picture of the tile in the stock launcher: the Qubix cube, 100 pixels wide, on nothing. *)
let picture () =
  let side = 100 and fine = 6 in
  (* The cube is 77 pixels high: the other icons there keep as much room around them. *)
  let edge = 48. in
  let place at step = (((float_of_int at +. ((float_of_int step +. 0.5) /. float_of_int fine)) -. (float_of_int side /. 2.)) /. edge) in
  Png.of_pixels ~width:side ~height:side (fun x y ->
      let points = List.init (fine * fine) (fun index -> cube_at (place x (index mod fine)) (place y (index / fine) +. 0.03)) in
      let hits = List.filter_map Fun.id points in
      let count = List.length hits in
      let mean part = if count = 0 then 0 else List.fold_left (fun sum hit -> sum + part hit) 0 hits / count in
      [ mean (fun (red, _, _) -> red); mean (fun (_, green, _) -> green); mean (fun (_, _, blue) -> blue); count * 255 / (fine * fine) ])

(* The files of the package, each with its place on the device. [programs] are (name, contents). *)
let files ~read ~programs =
  let packaged name = read ("packaging/" ^ name) in
  let unit_file name = ("usr/lib/systemd/user/" ^ name, packaged name, 0o644) in
  List.map (fun (name, contents) -> ("usr/lib/qubix/" ^ name, contents, 0o755)) programs
  @ [
      ("usr/bin/qubix", packaged "qubix", 0o755);
      ("usr/bin/qubix-update", packaged "qubix-update", 0o755);
      ("usr/bin/qubix-backup", packaged "qubix-backup", 0o755);
      ("usr/lib/qubix/rime-ice", packaged "rime-ice", 0o755);
      ("usr/lib/qubix/light-pin", packaged "light-pin", 0o755);
      unit_file "qubix.service";
      unit_file "qubix-launcher.service";
      unit_file "qubix-return.service";
      ("usr/lib/systemd/user/APPLaunch.service.d/50-qubix.conf", packaged "stock-launcher.conf", 0o644);
      (* These two belong to the whole system, not to a session: they are there when Qubix OS has ended already. *)
      ("usr/lib/systemd/system/qubix-leaving@.service", packaged "qubix-leaving@.service", 0o644);
      ("usr/lib/systemd/system-shutdown/qubix-dark", packaged "dark-when-off", 0o755);
      ("usr/share/polkit-1/rules.d/60-qubix.rules", packaged "60-qubix.rules", 0o644);
      ("usr/share/APPLaunch/applications/qubix.desktop", packaged "qubix.desktop", 0o644);
      ("usr/share/APPLaunch/share/images/qubix.png", picture (), 0o644);
      (* Where apt finds newer versions, and the key that signs them. *)
      ("etc/apt/sources.list.d/qubix-os.sources", packaged "apt/qubix-os.sources", 0o644);
      ("usr/share/keyrings/qubix-os-archive-keyring.gpg", dearmored (packaged "apt/qubix-os-archive-keyring.asc"), 0o644);
      ("usr/share/doc/qubix-os/copyright", Licences.text ~read [ "kit"; "rust"; "christmas-tree" ], 0o644);
    ]

(* Qubix is asked for at the start of every session. It opens only where the user chose it. *)
let links = [ ("usr/lib/systemd/user/default.target.wants/qubix.service", "../qubix.service") ]

(* The folders above these files, each before what is in it. *)
let folders_of paths =
  let rec above path = match Filename.dirname path with "." -> [] | folder -> above folder @ [ folder ] in
  List.sort_uniq compare (List.concat_map above paths)

(* What dpkg reads first. The size is in KB. *)
let control ~version ~size =
  String.concat "\n"
    [
      "Package: " ^ name;
      "Version: " ^ version;
      "Architecture: " ^ architecture;
      "Maintainer: Qubix OS (https://github.com/Qubik65536/qubix-os-cp0/issues)";
      Printf.sprintf "Installed-Size: %d" size;
      (* Pinyin and the apps in Rust need the C library, 2.36 at most. The rest is static. *)
      (* Rime and its words make Chinese input. Debian 12 has librime under its older name. *)
      (* gpiod 2 sets the pin of the display's light. *)
      (* pgrep and pkill of procps tell whether a test copy has the screen, and two launchers must never draw at once. *)
      (* qubix-update downloads with curl over HTTPS and checks our signature with gpgv. It and qubix-backup read and write JSON with Python. *)
      "Depends: libc6 (>= 2.36), systemd, passwd, util-linux, gpiod (>= 2), librime1t64 | librime1, rime-data-luna-pinyin, procps, ca-certificates, curl, gpgv, python3";
      "Recommends: alsa-utils, bluez, librime-plugin-lua, network-manager, openssh-client, pipewire-pulse, polkitd, rpicam-apps, unzip";
      "Suggests: codec2, rtl-sdr";
      "Section: misc";
      "Priority: optional";
      "Homepage: https://github.com/Qubik65536/qubix-os-cp0";
      "Description: A home screen and apps for the M5Stack CardputerZero";
      " Qubix OS runs beside the stock launcher. After the installation it is a tile";
      " there, and the command \"qubix launcher\" chooses which one starts with the";
      " device. Removing the package brings the stock launcher back.";
      "";
    ]

(* A program that compresses, with its input and output as files: OCaml has none of its own. *)
let compressed command suffix data =
  let from = Filename.temp_file "qubix" ".tar" in
  let into = from ^ suffix in
  Files.write from data;
  let status = Sys.command (Filename.quote_command (List.hd command) ~stdin:from ~stdout:into (List.tl command)) in
  let result = if status = 0 then Ok (Files.read into) else Error (List.hd command ^ " failed. It has to be installed on this computer.") in
  List.iter (fun path -> if Sys.file_exists path then Sys.remove path) [ from; into ];
  result

(* The files that dpkg reads besides control: the scripts it runs, and when it runs postinst again. *)
let scripts = [ "preinst"; "postinst"; "prerm"; "postrm"; "triggers" ]

(* Files of settings, which belong to whoever changes them. dpkg keeps a changed one when an update comes, and removes them only when the
   package is purged. It keeps their checksums itself, so they aren't among those of the other files. *)
let is_setting path = String.starts_with ~prefix:"etc/" path

(* The whole package. [compress] gets the tar of the files. *)
let assemble ~version ~scripts ~files ~compress =
  let paths = List.map (fun (path, _, _) -> path) files @ List.map fst links in
  let entries =
    List.map (fun folder -> Archive.Folder ("./" ^ folder)) (folders_of paths)
    @ List.map (fun (path, data, mode) -> Archive.File ("./" ^ path, data, mode)) files
    @ List.map (fun (path, target) -> Archive.Link ("./" ^ path, target)) links
  in
  let size = List.fold_left (fun sum (_, data, _) -> sum + ((String.length data + 1023) / 1024)) 0 files in
  let settings, others = List.partition (fun (path, _, _) -> is_setting path) files in
  let sums = String.concat "" (List.map (fun (path, data, _) -> Digest.to_hex (Digest.string data) ^ "  " ^ path ^ "\n") others) in
  let conffiles = String.concat "" (List.map (fun (path, _, _) -> "/" ^ path ^ "\n") settings) in
  let about =
    Archive.File ("./control", control ~version ~size, 0o644)
    :: Archive.File ("./md5sums", sums, 0o644)
    :: Archive.File ("./conffiles", conffiles, 0o644)
    :: List.map (fun (name, text) -> Archive.File ("./" ^ name, text, if name = "triggers" then 0o644 else 0o755)) scripts
  in
  let* data = compress (Archive.tar entries) in
  Ok (Archive.ar [ ("debian-binary", "2.0\n"); ("control.tar", Archive.tar about); ("data.tar.xz", data) ])

(* Whether a program names a folder, such as the one it was built in. A program has some million bytes, so only a slash
   starts a comparison. *)
let names_folder folder contents =
  let length = String.length folder in
  let rec from at =
    match String.index_from_opt contents at folder.[0] with
    | Some at when at + length <= String.length contents -> String.sub contents at length = folder || from (at + 1)
    | _ -> false
  in
  length > 0 && from 0

(* Says which programs would tell others where this folder is. [programs] are (name, contents). *)
let folder_warning ~folder programs =
  match List.filter_map (fun (name, contents) -> if names_folder folder contents then Some name else None) programs with
  | [] -> None
  | names ->
      Some
        (Printf.sprintf "These programs have the path of this folder in them: %s.\nIf others shouldn't see it, take the rustflags out of cargo's settings, or build in another folder."
           (String.concat ", " names))

(* Makes the package, and beside it the file with its checksum that qubix-update asks for. Returns the path of the package. *)
let make ~root =
  let at path = Filename.concat root path in
  let read path = Files.read (at path) in
  let* version = version_of (read "VERSION") in
  let prefix = at "zig-out/package" in
  let programs_folder = Filename.concat prefix "bin" in
  if Sys.file_exists programs_folder then Files.remove programs_folder;
  let* () = Commands.run_in root [ "zig"; "build"; "-Dtarget=aarch64-linux"; "-Dmax-scale=1"; "-Dstrip"; "--prefix"; prefix ] in
  let programs = Sys.readdir programs_folder |> Array.to_list |> List.sort compare |> List.map (fun name -> (name, Files.read (Filename.concat programs_folder name))) in
  Option.iter prerr_endline (folder_warning ~folder:(Unix.realpath root) programs);
  let scripts = List.map (fun name -> (name, read ("packaging/" ^ name))) scripts in
  let* package = assemble ~version ~scripts ~files:(files ~read ~programs) ~compress:(compressed [ "xz"; "-T1"; "-8"; "-c" ] ".xz") in
  let path = Filename.concat prefix (Printf.sprintf "%s_%s_%s.deb" name version architecture) in
  Files.write path package;
  Files.write (path ^ ".sha256") (Archive.sha256 package ^ "  " ^ Filename.basename path ^ "\n");
  Ok path

let build ~root =
  let* path = make ~root in
  let size = (Unix.stat path).st_size in
  Ok (Printf.sprintf "%s has %d MB.\nOver USB, ./qubix package --install builds and installs it in one go.\nWithout USB, copy it, its .sha256 file and packaging/qubix-update to the device, and type there: sudo ./qubix-update --file ./%s" path ((size + 524288) / 1048576) (Filename.basename path))
