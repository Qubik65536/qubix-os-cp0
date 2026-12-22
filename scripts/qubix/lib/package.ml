(* ./qubix package: builds Qubix OS for the device and packs it as a Debian package. *)

let ( let* ) = Result.bind

let name = "qubix-os"
let architecture = "arm64"

(* The value of .version = "…" in build.zig.zon. *)
let version_of manifest =
  let is_version line = String.starts_with ~prefix:".version =" (String.trim line) in
  match Option.map (String.split_on_char '"') (List.find_opt is_version (String.split_on_char '\n' manifest)) with
  | Some [ _; version; _ ] -> Ok version
  | _ -> Error "build.zig.zon has no version"

(* The picture of the tile in the stock launcher: the icon in the colours of the default theme, 96 pixels wide. *)
let picture rows =
  let side = 96 and zoom = 3 in
  let margin = (side - (List.length rows * zoom)) / 2 in
  let rows = Array.of_list rows in
  let color red green blue = ((red lsr 3) lsl 11) lor ((green lsr 2) lsl 5) lor (blue lsr 3) in
  let ink = color 0xff 0x7a 0x2f and paper = color 0x1a 0x20 0x28 in
  let frame = Bytes.create (side * side * 2) in
  for y = 0 to side - 1 do
    for x = 0 to side - 1 do
      let row = (y - margin) / zoom and column = (x - margin) / zoom in
      let is_ink = y >= margin && x >= margin && row < Array.length rows && column < String.length rows.(row) && rows.(row).[column] = '#' in
      Bytes.set_uint16_le frame (((y * side) + x) * 2) (if is_ink then ink else paper)
    done
  done;
  Png.of_rgb565 ~width:side ~height:side (Bytes.to_string frame)

(* The files of the package, each with its place on the device. [programs] are (name, contents). *)
let files ~read ~licences ~programs =
  let packaged name = read ("packaging/" ^ name) in
  let unit_file name = ("usr/lib/systemd/user/" ^ name, packaged name, 0o644) in
  let icon = Option.value (Shelf.icon_rows (packaged "icon.txt")) ~default:[] in
  List.map (fun (name, contents) -> ("usr/lib/qubix/" ^ name, contents, 0o755)) programs
  @ [
      ("usr/bin/qubix", packaged "qubix", 0o755);
      unit_file "qubix.service";
      unit_file "qubix-launcher.service";
      unit_file "qubix-return.service";
      ("usr/lib/systemd/user/APPLaunch.service.d/50-qubix.conf", packaged "stock-launcher.conf", 0o644);
      ("usr/share/polkit-1/rules.d/60-qubix.rules", packaged "60-qubix.rules", 0o644);
      ("usr/share/APPLaunch/applications/qubix.desktop", packaged "qubix.desktop", 0o644);
      ("usr/share/APPLaunch/share/images/qubix.png", picture icon, 0o644);
      ("usr/share/doc/qubix-os/copyright", String.concat "\n" (List.map (fun path -> Printf.sprintf "=== %s ===\n\n%s" path (read path)) licences), 0o644);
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
      (* Only the Pinyin program needs the C library. The rest is static. *)
      "Depends: libc6 (>= 2.36), systemd, passwd, util-linux";
      "Recommends: alsa-utils, bluez, network-manager, openssh-client, pipewire-pulse, polkitd, python3, rpicam-apps";
      "Suggests: codec2, librime1t64, rtl-sdr";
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

(* The whole package. [compress] gets the tar of the files. *)
let assemble ~version ~scripts ~files ~compress =
  let paths = List.map (fun (path, _, _) -> path) files @ List.map fst links in
  let entries =
    List.map (fun folder -> Archive.Folder ("./" ^ folder)) (folders_of paths)
    @ List.map (fun (path, data, mode) -> Archive.File ("./" ^ path, data, mode)) files
    @ List.map (fun (path, target) -> Archive.Link ("./" ^ path, target)) links
  in
  let size = List.fold_left (fun sum (_, data, _) -> sum + ((String.length data + 1023) / 1024)) 0 files in
  let sums = String.concat "" (List.map (fun (path, data, _) -> Digest.to_hex (Digest.string data) ^ "  " ^ path ^ "\n") files) in
  let about =
    Archive.File ("./control", control ~version ~size, 0o644)
    :: Archive.File ("./md5sums", sums, 0o644)
    :: List.map (fun (name, text) -> Archive.File ("./" ^ name, text, 0o755)) scripts
  in
  let* data = compress (Archive.tar entries) in
  Ok (Archive.ar [ ("debian-binary", "2.0\n"); ("control.tar", Archive.tar about); ("data.tar.xz", data) ])

let licences =
  [ "LICENSE"; "kit/assets/fonts/LICENSE.txt"; "kit/assets/fonts/LICENSE-fusion-pixel.txt"; "kit/assets/pinyin/LICENSE.txt"; "apps/christmas-tree/LICENSE" ]

let build ~root =
  let at path = Filename.concat root path in
  let read path = Files.read (at path) in
  let* version = version_of (read "build.zig.zon") in
  let prefix = at "zig-out/package" in
  let programs_folder = Filename.concat prefix "bin" in
  if Sys.file_exists programs_folder then Files.remove programs_folder;
  let* () = Commands.run_in root [ "zig"; "build"; "-Dtarget=aarch64-linux"; "-Dmax-scale=1"; "-Dstrip"; "--prefix"; prefix ] in
  let programs = Sys.readdir programs_folder |> Array.to_list |> List.sort compare |> List.map (fun name -> (name, Files.read (Filename.concat programs_folder name))) in
  let scripts = List.map (fun name -> (name, read ("packaging/" ^ name))) [ "postinst"; "prerm"; "postrm" ] in
  let* package = assemble ~version ~scripts ~files:(files ~read ~licences ~programs) ~compress:(compressed [ "xz"; "-T1"; "-8"; "-c" ] ".xz") in
  let path = Filename.concat prefix (Printf.sprintf "%s_%s_%s.deb" name version architecture) in
  Files.write path package;
  Ok (Printf.sprintf "%s, %d MB.\nOn the device: sudo apt install ./%s" path ((String.length package + 524288) / 1048576) (Filename.basename path))
