(* ./qubix: create an app from a template, run it in the emulator or on the device, and test it. *)

let usage =
  {|Usage: ./qubix <command>

  new <language> <app>   Create a small Counter app with tests, in zig, cpp, rust or ocaml
                         (--catalogue for the catalogue of all 72 demos instead).
  install <app>          Build it and put it on Home in the emulator, after the built-in pages
                         (--device to put it on Home on the device).
  uninstall <name>       Take an installed app off Home (--device on the device).
  apps                   List the installed apps (--device for those on the device).
  run <app>              Install it and open it from Home in the emulator.
  test <app>             Run its tests.
  check <app>            Look through it before you share it, and pack it for the Store.
  compare <app> <app>…   Run every demo with the same keys in each app and report frames that
                         differ from the first, such as templates/zig and templates/cpp. For
                         starters, such as templates/starter/zig, it runs the keys of Counter
                         (--only Name,Name to check some demos, --fuzz N for N runs of
                         random input instead).
  push [<app>]           Build Qubix OS and send it to the device as a test copy, beside the
                         one that is installed, and open it, or the app when given. When it
                         ends, the launcher from before comes back.
  package                Build Qubix OS as a Debian package, which stays on the device
                         (--install to install it there too, over USB).
  stop                   End the test copy on the device. The launcher from before comes back.
  log                    Show the log of Qubix OS on the device.
  key <key>…             Press keys in Qubix on the device, such as h i enter, ctrl+c or
                         esc:3200 to hold Esc for 3.2 s (--any to press them whatever runs).
  screenshot [<file>]    Save the device's screen as a PNG (in the temporary folder unless
                         a file is given).
  mirror                 Show the device's screen live in a window (--record home.mp4 to record
                         it too, --scale 4 for its size, --fps 15 for fewer pictures a second).

<app> is a name in apps/, or a path to a folder anywhere else. The commands for the device
reach it over ADB. docs/2-making-apps/06-qubix-command.md explains every command.|}

(* The launcher passes the repository and the folder it was called from. *)
let environment key = match Sys.getenv_opt key with Some value -> value | None -> Sys.getcwd ()

let ( let* ) = Result.bind

let print_apps place (folder, names) =
  if names = [] then Printf.printf "No apps are installed %s, in %s.\n" place folder
  else Printf.printf "These apps are installed %s, in %s:\n%s\n" place folder (String.concat "\n" (List.map (( ^ ) "  ") names))

(* Each command checks what stands after it, and answers a mistake with one sentence. *)
let run ~root ~cwd command arguments =
  let parse = Qubix.Arguments.parse ~command in
  let needs what = Error (Printf.sprintf "./qubix %s %s" command what) in
  let one_app act =
    let* found = parse arguments in
    match found.rest with [ app ] -> act app | _ -> needs (Printf.sprintf "needs one app, such as ./qubix %s my-app." command)
  in
  let nothing act =
    let* found = parse arguments in
    if found.rest = [] then act () else needs "takes nothing after it."
  in
  match command with
  | "new" -> (
      let* found = parse ~flags:[ "--catalogue" ] arguments in
      let catalogue = found.flags <> [] in
      match found.rest with
      | [ language; app ] ->
          let* folder = Qubix.Commands.create ~root ~cwd ~language ~catalogue app in
          let app = Qubix.Commands.shell app in
          if catalogue then Printf.printf "Created %s with the catalogue of demos.\n./qubix run %s opens it.\n" folder app
          else
            Printf.printf "Created %s, a Counter app.\nIts screen is %s. ./qubix run %s opens it, and ./qubix test %s runs its tests.\n" folder
              (Qubix.Commands.screen_file language) app app;
          Ok ()
      | _ -> needs "needs a language and a name, such as ./qubix new zig my-app.")
  | "install" -> (
      let* found = parse ~flags:[ "--device" ] arguments in
      match found.rest with
      | [ app ] when found.flags <> [] -> Qubix.Device.install ~root ~cwd app |> Result.map print_endline
      | [ app ] ->
          let* name, folder, note = Qubix.Commands.install ~root ~cwd app in
          Printf.printf "Installed %s in %s. Home shows it after the built-in pages.%s\n" name folder note;
          Ok ()
      | _ -> needs "needs one app, such as ./qubix install my-app.")
  | "uninstall" -> (
      let* found = parse ~flags:[ "--device" ] arguments in
      match found.rest with
      | [ name ] -> (if found.flags <> [] then Qubix.Device.uninstall name else Qubix.Installed.remove name) |> Result.map print_endline
      | _ -> needs "needs the name of one app, such as ./qubix uninstall my-app.")
  | "apps" ->
      let* found = parse ~flags:[ "--device" ] arguments in
      if found.rest <> [] then needs "takes only --device."
      else if found.flags = [] then Ok (print_apps "for the emulator" (Qubix.Installed.apps ()))
      else
        let* target, folder, names = Qubix.Device.apps () in
        Ok (print_apps (Printf.sprintf "on the device, in %s" (Qubix.Device.target_name target)) (folder, names))
  | "run" -> one_app (Qubix.Commands.run ~root ~cwd)
  | "test" -> one_app (fun app -> Qubix.Commands.test ~root ~cwd app |> Result.map (fun () -> print_endline "All tests passed."))
  | "check" -> one_app (fun app -> Qubix.Shelf.check ~root ~cwd app |> Result.map print_endline)
  | "compare" ->
      let* found = parse ~valued:[ "--only"; "--fuzz" ] arguments in
      let* fuzz = Qubix.Arguments.fuzz found in
      let* only = Qubix.Arguments.only found in
      if fuzz > 0 && only <> [] then Error "--fuzz presses random keys in the whole catalogue, so it doesn't go with --only."
      else Qubix.Commands.compare ~root ~cwd ~only ~fuzz found.rest |> Result.map print_endline
  | "push" -> (
      let* found = parse arguments in
      match found.rest with
      | [] -> Qubix.Device.push ~root ~cwd None |> Result.map print_endline
      | [ app ] -> Qubix.Device.push ~root ~cwd (Some app) |> Result.map print_endline
      | _ -> needs "takes one app at most, such as ./qubix push my-app.")
  | "package" ->
      let* found = parse ~flags:[ "--install" ] arguments in
      if found.rest <> [] then needs "takes only --install."
      else (if found.flags = [] then Qubix.Package.build ~root else Qubix.Device.package ~root) |> Result.map print_endline
  | "stop" -> nothing (fun () -> Qubix.Device.stop () |> Result.map print_endline)
  | "log" -> nothing (fun () -> Qubix.Device.log () |> Result.map print_string)
  | "key" ->
      let* found = parse ~flags:[ "--any" ] arguments in
      Qubix.Device.key ~any:(found.flags <> []) found.rest
  | "screenshot" -> (
      let* found = parse arguments in
      match found.rest with
      | [] -> Qubix.Device.screenshot None |> Result.map print_endline
      | [ path ] -> Qubix.Device.screenshot (Some (if Filename.is_relative path then Filename.concat cwd path else path)) |> Result.map print_endline
      | _ -> needs "takes one file at most, such as ./qubix screenshot home.png.")
  | "mirror" ->
      let* found = parse ~valued:[ "--record"; "--scale"; "--fps" ] arguments in
      let* scale = Qubix.Arguments.number found "--scale" ~default:3 ~most:8 ~example:4 in
      let* fps = Qubix.Arguments.number found "--fps" ~default:30 ~most:60 ~example:15 in
      if found.rest <> [] then needs "takes only options, such as ./qubix mirror --record home.mp4."
      else Qubix.Mirror.run ~cwd ~record:(List.assoc_opt "--record" found.values) ~scale ~fps () |> Result.map print_endline
  | _ -> Error (Printf.sprintf "There is no command %s. ./qubix help lists the commands." command)

let () =
  Random.self_init ();
  (* compare writes to apps that may have quit; that is a result, not a reason to stop. *)
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = environment "QUBIX_ROOT" and cwd = environment "QUBIX_CWD" in
  Qubix.Installed.anchor ~cwd;
  let result =
    match List.tl (Array.to_list Sys.argv) with
    | [] | ("help" | "-h" | "--help") :: _ -> Ok (print_endline usage)
    | _ :: arguments when List.mem "--help" arguments || List.mem "-h" arguments -> Ok (print_endline usage)
    | command :: arguments -> (
        try run ~root ~cwd command arguments with
        | Sys_error message | Failure message -> Error message
        | Unix.Unix_error (code, _, path) -> Error (Printf.sprintf "%s: %s." path (Unix.error_message code)))
  in
  match result with
  | Ok () -> ()
  | Error message ->
      prerr_endline message;
      exit 1
