(* The commands: new, install, run, test and compare. installed.ml has the apps folder, and device.ml push and the other
   device commands. *)

type language = {
  (* Fills in the app's name and the path to the kit, given the app's folder from the repository,
     the template's path to the kit, a file's path in the template and its text. *)
  customise : name:string -> place:string -> template_kit:string -> kit:string -> string -> string -> (string, string) result;
  build : string list;
  (* Where the build puts the program, given the app's folder. *)
  program : string -> string;
  test : string list;
}

let conf_with_name name text =
  String.split_on_char '\n' text
  |> List.map (fun line -> if String.starts_with ~prefix:"name =" line then "name = " ^ name else line)
  |> String.concat "\n"

(* Replaces each text by its partner, all in one pass, so that no replacement is replaced again.
   Where two of them start at one place, the first of the list counts. *)
let replace_all pairs text =
  let result = Buffer.create (String.length text) in
  let starts at part = at + String.length part <= String.length text && String.sub text at (String.length part) = part in
  let rec go at =
    if at < String.length text then
      match List.find_opt (fun (part, _) -> starts at part) pairs with
      | Some (part, replacement) ->
          Buffer.add_string result replacement;
          go (at + String.length part)
      | None ->
          Buffer.add_char result text.[at];
          go (at + 1)
  in
  go 0;
  Buffer.contents result

(* A path as an argument of a command that is copied into a shell. *)
let shell path =
  let plain = String.for_all (function 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '/' -> true | _ -> false) in
  if plain path then path else Filename.quote path

(* A path as the target of a Markdown link. A space or a parenthesis would end the link, and after a # comes the place on the
   page. Letters beyond ASCII stay readable. *)
let link path =
  let encoded = function
    | ('a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '-' | '_' | '.' | '~' | '/' | '\128' .. '\255') as plain -> String.make 1 plain
    | other -> Printf.sprintf "%%%02X" (Char.code other)
  in
  String.concat "" (List.map encoded (List.of_seq (String.to_seq path)))

(* README.md and AGENTS.md of a starter are written for an app called my-app in apps/, but with
   links from the starter's own folder, so that they work there too. An app elsewhere gets its own
   place in the commands and its own way to the repository in the links. *)
let guide ~name ~place ~template_kit ~kit text =
  let template_root = Filename.dirname template_kit and root = Filename.dirname kit in
  replace_all
    [
      ("](" ^ template_root, "](" ^ link root);
      ("cd " ^ template_root ^ "/emulator", "cd " ^ shell (root ^ "/emulator"));
      ("cd " ^ template_root, "cd " ^ shell root);
      (template_root, root);
      ("apps/my-app", shell place);
      ("my-app", name);
      ("my_app", App.identifier name);
    ]
    text

(* zig build builds every template: Zig directly, C++ with Zig's compiler, and Rust and OCaml
   through cargo and dune. Each has a build.zig.zon that names the package and the kit. *)
let zig_built =
  {
    customise =
      (fun ~name ~place ~template_kit ~kit path text ->
        match path with
        | "build.zig.zon" -> Zig.manifest ~name:(App.identifier name) ~kit text
        | "Cargo.toml" | "qubix/dune" | "test/dune" -> Zig.kit_paths ~template_kit ~kit ~path text
        | "app.conf" -> App.check_size (conf_with_name name text)
        | "README.md" | "AGENTS.md" -> Ok (guide ~name ~place ~template_kit ~kit text)
        | _ -> Ok text);
    build = [ "zig"; "build" ];
    program =
      (fun folder ->
        let manifest = Filename.concat folder "build.zig.zon" in
        let name = if Sys.file_exists manifest then Zig.package_name (Files.read manifest) else None in
        let name = Option.value name ~default:(App.identifier (Filename.basename folder)) in
        Filename.concat folder (Filename.concat "zig-out/bin" (name ^ if Sys.win32 then ".exe" else "")));
    test = [ "zig"; "build"; "test"; "--summary"; "failures" ];
  }

let languages = [ ("zig", zig_built); ("cpp", zig_built); ("rust", zig_built); ("ocaml", zig_built) ]
let planned = []

let language_named key =
  match List.assoc_opt key languages with
  | Some language -> Ok language
  | None when List.mem key planned -> Error (key ^ " templates are planned.")
  | None -> Error (Printf.sprintf "The language %S is unknown. Choose zig, cpp, rust or ocaml." key)

(* Runs a program in a folder and stops on failure. *)
let run_in folder command =
  let here = Sys.getcwd () in
  Sys.chdir folder;
  let status = Sys.command (Filename.quote_command (List.hd command) (List.tl command)) in
  Sys.chdir here;
  if status = 0 then Ok () else Error (String.concat " " command ^ " failed in " ^ folder ^ ".")

let ( let* ) = Result.bind

(* What ./qubix new copies: the Counter starter, or with --catalogue the demo catalogue, which
   stays in templates/<language> so that the browser catalogue, compare and the CI find it where
   they always did. The path to the kit is the template's own, from its folder. *)
let template ~root ~catalogue key =
  let templates = Filename.concat root "templates" in
  if catalogue then (Filename.concat templates key, "../../kit")
  else (Filename.concat (Filename.concat templates "starter") key, "../../../kit")

(* The file a new starter app is edited in first: its screen. *)
let screen_file language =
  "src/screens/counter." ^ match language with "cpp" -> "cpp" | "rust" -> "rs" | "ocaml" -> "ml" | _ -> "zig"

let create ~root ~cwd ~language:key ~catalogue argument =
  let* language = language_named key in
  let folder = App.folder ~root ~cwd argument in
  let name = Filename.basename folder in
  if not (App.valid_name name) then
    Error (App.bad_name name)
  else if List.mem name (App.names_of_system ~root) then Error (App.taken_name name)
  else if Files.kind folder <> Files.Nothing then Error (folder ^ " already exists.")
  else begin
    Files.make_folder folder;
    let kit = Files.relative ~from:folder (Filename.concat root "kit") in
    let place = Files.relative ~from:root folder in
    (* The commands take a path only when it has a slash. *)
    let place = if String.contains place '/' then place else "./" ^ place in
    let failure = ref None in
    let source, template_kit = template ~root ~catalogue key in
    let change path text =
      match language.customise ~name ~place ~template_kit ~kit path text with
      | Ok text -> text
      | Error message ->
          failure := Some message;
          text
    in
    Files.copy_tree ~source ~destination:folder ~change;
    match !failure with
    | Some message -> Error message
    | None -> Ok folder
  end

let open_app ~root ~cwd argument =
  let folder = App.folder ~root ~cwd argument in
  let* conf = App.read_conf folder in
  let* language = language_named conf.language in
  Ok (folder, conf, language)

(* Whether an app is one of those that come with Qubix OS, from its own folder in the repository. Go, OCaml and Rust are built from
   the folder of Python, so a folder of their name is somebody's own. *)
let is_built_in ~root folder (conf : App.conf) =
  let own = match conf.name with "catalogue" -> [ "templates"; "zig" ] | "go" | "ocaml" | "rust" -> [ "apps"; "python" ] | name -> [ "apps"; name ] in
  let own = List.fold_left Filename.concat root own in
  List.mem conf.name (App.built_in_names ~root)
  && Sys.file_exists own
  && Unix.realpath own = Unix.realpath folder

(* Another app of such a name would be installed, but Home wouldn't show it. *)
let check_name ~root folder (conf : App.conf) =
  if List.mem conf.name (App.names_of_system ~root) && not (is_built_in ~root folder conf) then
    Error ("app.conf: " ^ App.taken_name conf.name)
  else Ok ()

(* The answer to installing one of those. It may be missing on Home, if the build there left it out. *)
let built_in name hint = Error (Printf.sprintf "%s comes with Qubix OS, so it isn't installed on its own. %s" name hint)

(* Builds the app and copies its program, app.conf and icon into the apps folder. Returns its name, its folder there,
   and a note. *)
let install ~root ~cwd argument =
  let* folder, conf, language = open_app ~root ~cwd argument in
  let* () = check_name ~root folder conf in
  if is_built_in ~root folder conf then built_in conf.name (Printf.sprintf "./qubix run %s opens it." (shell argument))
  else
    (* Known before the build, which takes a while. *)
    let place = Filename.concat (Installed.folder ()) conf.name in
    let of_system = App.names_of_system ~root in
    let* () = Installed.check_room ~of_system conf.name in
    let* () = run_in folder language.build in
    let* note =
      Installed.replace ~of_system conf.name (fun into ->
          let program = Filename.concat into Installed.program in
          Files.write program (Files.read (language.program (Unix.realpath folder)));
          Unix.chmod program 0o755;
          Files.write (Filename.concat into "app.conf") (Files.read (Filename.concat folder "app.conf"));
          let icon = Filename.concat folder conf.icon in
          if Sys.file_exists icon then Files.write (Filename.concat into "icon.txt") (Files.read icon))
    in
    Ok (conf.name, place, note)

(* Installs the app and starts Qubix OS in the emulator with the app open. Esc at its top
   level, or holding Esc, brings Home back with the app on its own page. An app of Qubix OS is built with it, so it
   isn't installed. *)
let run ~root ~cwd argument =
  let* folder, conf, _ = open_app ~root ~cwd argument in
  let* () = if is_built_in ~root folder conf then Ok () else install ~root ~cwd argument |> Result.map ignore in
  let* () = run_in root [ "zig"; "build" ] in
  Unix.putenv "QUBIX_OPEN" conf.name;
  let system = List.fold_left Filename.concat root [ "zig-out"; "bin"; "qubix-system" ] in
  (* The first build takes minutes, so its progress shows. Without it the command seems to hang. *)
  print_endline "Opening the emulator in its own window. The first time, building it takes a few minutes.";
  run_in (Filename.concat root "emulator") [ "cargo"; "run"; "--"; system ]

let test ~root ~cwd argument =
  let* folder, _, language = open_app ~root ~cwd argument in
  run_in folder language.test

(* Builds each app and runs the same walk in all of them: every demo of a catalogue, or the keys
   of the Counter starter. The first app is the reference. *)
let compare ~root ~cwd ~only ~fuzz arguments =
  (* A catalogue has its demos in src/demos; a starter has none and gets the Counter walk. *)
  let is_catalogue folder = Sys.file_exists (Filename.concat folder "src/demos") in
  let* () = if List.length arguments < 2 then Error "./qubix compare needs two apps or more." else Ok () in
  let* folders =
    List.fold_left
      (fun result argument ->
        let* folders = result in
        let* folder, _, _ = open_app ~root ~cwd argument in
        Ok (folders @ [ folder ]))
      (Ok []) arguments
  in
  let catalogue = List.exists is_catalogue folders in
  let* () =
    if catalogue && not (List.for_all is_catalogue folders) then Error "./qubix compare needs apps of one kind: catalogues of demos, or starters."
    else Ok ()
  in
  let names = if catalogue then Compare.demo_names (List.hd folders) else [] in
  let unknown = List.filter (fun name -> not (List.mem name names)) only in
  let* () =
    if (not catalogue) && only <> [] then Error "--only names demos, and a starter has none."
    else if catalogue && names = [] then Error (Printf.sprintf "No demo with a name is in %s/src/demos." (List.hd folders))
    else if unknown <> [] then
      Error (Printf.sprintf "%s has no demo with the name %s." (List.hd arguments) (String.concat ", " unknown))
    else Ok ()
  in
  let built argument =
    let* folder, _, language = open_app ~root ~cwd argument in
    let* () = run_in folder language.build in
    Ok (language.program (Unix.realpath folder))
  in
  let* apps =
    List.fold_left
      (fun result argument ->
        let* apps = result in
        let* app = built argument in
        Ok (apps @ [ app ]))
      (Ok []) arguments
  in
  let reference = List.hd apps and others = List.tl apps in
  let names = if only = [] then names else List.filter (fun name -> List.mem name only) names in
  let runs = if catalogue then Compare.catalogue_runs ~fuzz_runs:fuzz names else Compare.counter_runs ~fuzz_runs:fuzz () in
  (* Its own folder, so that two compares at once don't share a framebuffer, and which nobody else may open. It stays
     only when there is something in it to look at. *)
  let output = Filename.temp_dir "qubix-compare-" "" in
  let discard () = try Files.remove output with Sys_error _ | Unix.Unix_error _ -> () in
  let* report =
    match Compare.programs ~runs ~reference ~others ~output () with
    | report -> Ok report
    | exception Failure message -> Error (Printf.sprintf "%s The apps' log is in %s." message output)
    | exception failure ->
        discard ();
        raise failure
  in
  if report.Compare.differing = [] then discard ();
  if report.differing = [] && fuzz > 0 then Ok (Printf.sprintf "The %d frames of %d random runs are all the same." report.frames fuzz)
  else if report.differing = [] && catalogue then
    Ok (Printf.sprintf "The %d frames of %d demos are all the same." report.frames (List.length names))
  else if report.differing = [] then Ok (Printf.sprintf "The %d frames of %d runs are all the same." report.frames (List.length runs))
  else
    Error
      (String.concat "\n" report.differing
      ^ Printf.sprintf "\n%d runs of %d frames differ. The pictures and the apps' log are in %s." (List.length report.differing)
          report.frames output)
