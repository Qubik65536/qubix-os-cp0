(* The commands: new, run, test and push. *)

type language = {
  (* Fills in the app's name and the path to the kit, given a file's path in the template and its text. *)
  customise : name:string -> kit:string -> string -> string -> (string, string) result;
  build : string list;
  (* Where the build puts the program, inside the app's folder. *)
  program : string -> string;
  test : string list;
}

let conf_with_name name text =
  String.split_on_char '\n' text
  |> List.map (fun line -> if String.starts_with ~prefix:"name =" line then "name = " ^ name else line)
  |> String.concat "\n"

(* zig build builds every template: Zig directly, C++ with Zig's compiler, and Rust and OCaml
   through cargo and dune. Each has a build.zig.zon that names the package and the kit. *)
let zig_built =
  {
    customise =
      (fun ~name ~kit path text ->
        match path with
        | "build.zig.zon" -> Zig.manifest ~name:(App.identifier name) ~kit text
        | "app.conf" -> Ok (conf_with_name name text)
        | _ -> Ok text);
    build = [ "zig"; "build" ];
    program = (fun name -> Filename.concat "zig-out/bin" (App.identifier name));
    test = [ "zig"; "build"; "test"; "--summary"; "failures" ];
  }

let languages = [ ("zig", zig_built); ("cpp", zig_built); ("rust", zig_built); ("ocaml", zig_built) ]
let planned = []

let language_named key =
  match List.assoc_opt key languages with
  | Some language -> Ok language
  | None when List.mem key planned -> Error (key ^ " templates are planned.")
  | None -> Error ("unknown language: " ^ key ^ ". Choose zig, cpp, rust or ocaml.")

(* Runs a program in a folder and stops on failure. *)
let run_in folder command =
  let here = Sys.getcwd () in
  Sys.chdir folder;
  let status = Sys.command (Filename.quote_command (List.hd command) (List.tl command)) in
  Sys.chdir here;
  if status = 0 then Ok () else Error (String.concat " " command ^ " failed in " ^ folder)

let ( let* ) = Result.bind

let create ~root ~cwd ~language:key argument =
  let* language = language_named key in
  let folder = App.folder ~root ~cwd argument in
  let name = Filename.basename folder in
  if not (App.valid_name name) then
    Error (name ^ " is not a valid name: use lowercase letters, digits and hyphens, starting with a letter")
  else if Sys.file_exists folder then Error (folder ^ " already exists")
  else begin
    Files.make_folder folder;
    let kit = Files.relative ~from:folder (Filename.concat root "kit") in
    let failure = ref None in
    let change path text =
      match language.customise ~name ~kit path text with
      | Ok text -> text
      | Error message ->
          failure := Some message;
          text
    in
    Files.copy_tree ~source:(Filename.concat (Filename.concat root "templates") key) ~destination:folder ~change;
    match !failure with
    | Some message -> Error message
    | None -> Ok folder
  end

let open_app ~root ~cwd argument =
  let folder = App.folder ~root ~cwd argument in
  let* conf = App.read_conf folder in
  let* language = language_named conf.language in
  Ok (folder, conf, language)

let run ~root ~cwd argument =
  let* folder, conf, language = open_app ~root ~cwd argument in
  let* () = run_in folder language.build in
  let program = Filename.concat (Unix.realpath folder) (language.program conf.name) in
  run_in (Filename.concat root "emulator") [ "cargo"; "run"; "--quiet"; "--"; program ]

let test ~root ~cwd argument =
  let* folder, _, language = open_app ~root ~cwd argument in
  run_in folder language.test
