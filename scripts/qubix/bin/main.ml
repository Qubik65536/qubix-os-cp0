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

<app> is a name in apps/, or a path to a folder anywhere else. The commands for the device
reach it over ADB. docs/2-making-apps/06-qubix-command.md explains every command.|}

(* The launcher passes the repository and the folder it was called from. *)
let environment key = match Sys.getenv_opt key with Some value -> value | None -> Sys.getcwd ()

(* Takes --device out of the arguments, and says whether it was there. *)
let for_device arguments = (List.mem "--device" arguments, List.filter (( <> ) "--device") arguments)

let print_apps place (folder, names) =
  if names = [] then Printf.printf "No apps are installed %s, in %s.\n" place folder
  else Printf.printf "These apps are installed %s, in %s:\n%s\n" place folder (String.concat "\n" (List.map (( ^ ) "  ") names))

let () =
  Random.self_init ();
  (* compare writes to apps that may have quit; that is a result, not a reason to stop. *)
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = environment "QUBIX_ROOT" and cwd = environment "QUBIX_CWD" in
  let result =
    match List.tl (Array.to_list Sys.argv) with
    | "new" :: arguments -> (
        let catalogue = List.mem "--catalogue" arguments in
        match List.filter (( <> ) "--catalogue") arguments with
        | [ language; app ] ->
            Qubix.Commands.create ~root ~cwd ~language ~catalogue app
            |> Result.map (fun folder ->
                   if catalogue then Printf.printf "Created %s with the catalogue of demos.\n./qubix run %s opens it.\n" folder app
                   else
                     Printf.printf "Created %s, a Counter app.\nIts screen is %s. ./qubix run %s opens it, and ./qubix test %s runs its tests.\n"
                       folder (Qubix.Commands.screen_file language) app app)
        | _ -> Error usage)
    | "install" :: arguments -> (
        match for_device arguments with
        | false, [ app ] ->
            Qubix.Commands.install ~root ~cwd app
            |> Result.map (fun (name, folder) -> Printf.printf "Installed %s in %s. Home shows it after the built-in pages.\n" name folder)
        | true, [ app ] -> Qubix.Device.install ~root ~cwd app |> Result.map print_endline
        | _ -> Error usage)
    | "uninstall" :: arguments -> (
        match for_device arguments with
        | false, [ name ] -> Qubix.Commands.uninstall name |> Result.map (fun () -> Printf.printf "Uninstalled %s.\n" name)
        | true, [ name ] -> Qubix.Device.uninstall name |> Result.map print_endline
        | _ -> Error usage)
    | "apps" :: arguments -> (
        match for_device arguments with
        | false, [] -> Ok (print_apps "for the emulator" (Qubix.Commands.apps ()))
        | true, [] -> Qubix.Device.apps () |> Result.map (print_apps "on the device")
        | _ -> Error usage)
    | [ "run"; app ] -> Qubix.Commands.run ~root ~cwd app
    | [ "test"; app ] -> Qubix.Commands.test ~root ~cwd app |> Result.map (fun () -> print_endline "All tests passed.")
    | [ "check"; app ] -> Qubix.Shelf.check ~root ~cwd app |> Result.map print_endline
    | "compare" :: arguments ->
        let rec split only fuzz apps = function
          | "--only" :: names :: rest -> split (String.split_on_char ',' names) fuzz apps rest
          | "--fuzz" :: count :: rest -> split only (int_of_string count) apps rest
          | app :: rest -> split only fuzz (apps @ [ app ]) rest
          | [] -> (only, fuzz, apps)
        in
        let only, fuzz, apps = split [] 0 [] arguments in
        Qubix.Commands.compare ~root ~cwd ~only ~fuzz apps |> Result.map print_endline
    | [ "push" ] -> Qubix.Device.push ~root ~cwd None |> Result.map print_endline
    | [ "push"; app ] -> Qubix.Device.push ~root ~cwd (Some app) |> Result.map print_endline
    | [ "package" ] -> Qubix.Package.build ~root |> Result.map print_endline
    | [ "package"; "--install" ] -> Qubix.Device.package ~root |> Result.map print_endline
    | [ "stop" ] -> Qubix.Device.stop () |> Result.map print_endline
    | [ "log" ] -> Qubix.Device.log () |> Result.map print_string
    | "key" :: keys -> Qubix.Device.key ~any:(List.mem "--any" keys) (List.filter (( <> ) "--any") keys)
    | [ "screenshot" ] -> Qubix.Device.screenshot None |> Result.map print_endline
    | [ "screenshot"; path ] -> Qubix.Device.screenshot (Some (if Filename.is_relative path then Filename.concat cwd path else path)) |> Result.map print_endline
    | [] | [ ("help" | "-h" | "--help") ] ->
        print_endline usage;
        Ok ()
    | _ -> Error usage
  in
  match result with
  | Ok () -> ()
  | Error message ->
      prerr_endline message;
      exit 1
