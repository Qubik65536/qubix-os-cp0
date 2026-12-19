(* ./qubix: create an app from a template, run it in the emulator and test it. *)

let usage =
  {|usage: ./qubix <command>

  new <language> <app>   create an app with the demo catalogue (zig, cpp, rust or ocaml)
  run <app>              build it and open it in the emulator
  test <app>             run its tests
  push <app>             planned: build it, send it to the device, open it

<app> is a name in apps/, or a path to a folder anywhere else.|}

(* The launcher passes the repository and the folder it was called from. *)
let environment key = match Sys.getenv_opt key with Some value -> value | None -> Sys.getcwd ()

let () =
  Random.self_init ();
  let root = environment "QUBIX_ROOT" and cwd = environment "QUBIX_CWD" in
  let result =
    match List.tl (Array.to_list Sys.argv) with
    | [ "new"; language; app ] ->
        Qubix.Commands.create ~root ~cwd ~language app
        |> Result.map (fun folder ->
               Printf.printf "Created %s.\nTry it: ./qubix run %s\n" folder app)
    | [ "run"; app ] -> Qubix.Commands.run ~root ~cwd app
    | [ "test"; app ] -> Qubix.Commands.test ~root ~cwd app |> Result.map (fun () -> print_endline "All tests passed.")
    | [ "push"; _ ] -> Error "push needs a device. It comes with the Debian package, step 6 of the plan."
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
