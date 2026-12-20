(* ./qubix: create an app from a template, run it in the emulator and test it. *)

let usage =
  {|usage: ./qubix <command>

  new <language> <app>   create an app with the demo catalogue (zig, cpp, rust or ocaml)
  install <app>          build it and put it on Home in the emulator, on a page of its own
  uninstall <name>       take an installed app off Home
  run <app>              install it and open it from Home in the emulator
  test <app>             run its tests
  compare <app> <app>…   run every demo with the same keys in each app and report frames that
                         differ from the first, such as templates/zig and templates/cpp
                         (--only Name,Name to check some demos, --fuzz N for N runs of
                         random input instead)
  push <app>             planned: build it, send it to the device, open it

<app> is a name in apps/, or a path to a folder anywhere else. Installed apps go into
QUBIX_APPS, or else ~/.local/share/qubix/apps, where Qubix OS finds them.|}

(* The launcher passes the repository and the folder it was called from. *)
let environment key = match Sys.getenv_opt key with Some value -> value | None -> Sys.getcwd ()

let () =
  Random.self_init ();
  (* compare writes to apps that may have quit; that is a result, not a reason to stop. *)
  Sys.set_signal Sys.sigpipe Sys.Signal_ignore;
  let root = environment "QUBIX_ROOT" and cwd = environment "QUBIX_CWD" in
  let result =
    match List.tl (Array.to_list Sys.argv) with
    | [ "new"; language; app ] ->
        Qubix.Commands.create ~root ~cwd ~language app
        |> Result.map (fun folder ->
               Printf.printf "Created %s.\nTry it: ./qubix run %s\n" folder app)
    | [ "install"; app ] ->
        Qubix.Commands.install ~root ~cwd app
        |> Result.map (fun (name, folder) -> Printf.printf "Installed %s in %s. Home shows it after the built-in pages.\n" name folder)
    | [ "uninstall"; name ] -> Qubix.Commands.uninstall name |> Result.map (fun () -> Printf.printf "Uninstalled %s.\n" name)
    | [ "run"; app ] -> Qubix.Commands.run ~root ~cwd app
    | [ "test"; app ] -> Qubix.Commands.test ~root ~cwd app |> Result.map (fun () -> print_endline "All tests passed.")
    | "compare" :: arguments ->
        let rec split only fuzz apps = function
          | "--only" :: names :: rest -> split (String.split_on_char ',' names) fuzz apps rest
          | "--fuzz" :: count :: rest -> split only (int_of_string count) apps rest
          | app :: rest -> split only fuzz (apps @ [ app ]) rest
          | [] -> (only, fuzz, apps)
        in
        let only, fuzz, apps = split [] 0 [] arguments in
        Qubix.Commands.compare ~root ~cwd ~only ~fuzz apps |> Result.map print_endline
    | [ "push"; _ ] -> Error "push needs a device. It comes with the Debian package, step 8 of the plan."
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
