(* The apps folder of the emulator: what is installed there, and installing, replacing and removing an app so that
   the last version that worked is never lost, and nothing goes that isn't an app. *)

let ( let* ) = Result.bind

(* Where installed apps live, for Qubix OS in the emulator: QUBIX_APPS, or the same folder as
   on the device. *)
let folder () =
  match Sys.getenv_opt "QUBIX_APPS" with
  | Some folder when folder <> "" -> folder
  | _ -> List.fold_left Filename.concat (Sys.getenv "HOME") [ ".local"; "share"; "qubix"; "apps" ]

(* The program's name in an installed app's folder; Qubix OS looks for it. *)
let program = if Sys.win32 then "app.exe" else "app"

(* An app is prepared, and an old one waits, in this folder beside the apps folder: on the same disk, and where
   Home doesn't look. *)
let work_folder () = Filename.concat (Filename.dirname (folder ())) ".qubix-install"

(* A relative folder counts from where the user is. The emulator runs in another folder, so it gets the whole path:
   otherwise it would look for the app, or for the user's files, in a place that nobody meant. *)
let anchor ~cwd =
  let fix variable =
    match Sys.getenv_opt variable with
    | Some folder when folder <> "" && Filename.is_relative folder -> Unix.putenv variable (Filename.concat cwd folder)
    | _ -> ()
  in
  List.iter fix [ "QUBIX_APPS"; "QUBIX_HOME" ]

let error_text = function
  | Sys_error text -> Some text
  | Unix.Unix_error (code, _, path) -> Some (if path = "" then Unix.error_message code else path ^ ": " ^ Unix.error_message code)
  | _ -> None

(* What is at an app's place in the apps folder. *)
type place = Free | App | Linked | Foreign of string

let place name =
  let path = Filename.concat (folder ()) name in
  match Files.kind path with
  | Files.Nothing -> Free
  | Link -> Linked
  | File -> Foreign "It is a file."
  | Folder -> (
      let conf = Filename.concat path "app.conf" in
      match Files.kind conf with
      | File -> (
          match App.value (Files.read conf) "name" with
          | Some found when found = name -> App
          | Some found -> Foreign (Printf.sprintf "Its app.conf names %s." found)
          | None -> Foreign "Its app.conf has no name.")
      | Link -> Foreign "Its app.conf is a link to another file."
      | Nothing | Folder -> Foreign "It has no app.conf.")

let not_ours name why =
  Error
    (Printf.sprintf "%s isn't the app %s, so nothing has changed. %s Move it to another place, or delete it yourself, and try again."
       (Filename.concat (folder ()) name) name why)

(* Only one ./qubix at a time changes the apps folder. The lock ends with the program, however that ends. *)
let alone act =
  let work = work_folder () in
  Files.make_folder work;
  let lock = Unix.openfile (Filename.concat work "lock") [ Unix.O_RDWR; Unix.O_CREAT; Unix.O_CLOEXEC ] 0o644 in
  Fun.protect
    ~finally:(fun () -> Unix.close lock)
    (fun () ->
      Unix.lockf lock Unix.F_LOCK 0;
      act work)

(* Finishes what an interrupted command left. An app that was being replaced comes back if its place is empty.
   Everything else there was half made or on its way out. Returns the names of those that came back. *)
let repair work =
  let from name =
    let path = Filename.concat work name in
    let app = if String.starts_with ~prefix:"old-" name then String.sub name 4 (String.length name - 4) else "" in
    let home = Filename.concat (folder ()) app in
    if app <> "" && Files.kind home = Files.Nothing then begin
      Files.make_folder (folder ());
      Unix.rename path home;
      Some app
    end
    else begin
      if name <> "lock" then Files.remove path;
      None
    end
  in
  List.filter_map from (List.sort compare (Array.to_list (Sys.readdir work)))

let tell_repaired names =
  List.iter (Printf.eprintf "The last change of %s was interrupted. The version from before is back.\n%!") names

(* Puts a new version of an app in place of the one that is there. [fill] makes it in an empty folder first. The old
   one comes back if anything fails. Returns a note about a link that was there. *)
let replace ?(rename = Unix.rename) name fill =
  let there = Filename.concat (folder ()) name in
  let change work =
    tell_repaired (repair work);
    let* note =
      match place name with
      | Foreign why -> not_ours name why
      | Linked -> Ok (Printf.sprintf " It takes the place of a link. The folder that the link led to, %s, is as it was." (Unix.readlink there))
      | Free | App -> Ok ""
    in
    let fresh = Filename.concat work ("new-" ^ name) and old = Filename.concat work ("old-" ^ name) in
    match
      Files.make_folder fresh;
      fill fresh;
      Files.make_folder (folder ());
      if Files.kind there <> Files.Nothing then rename there old;
      rename fresh there
    with
    | () ->
        (* The app is installed. What can't be deleted now goes with the next change. *)
        (try Files.remove old with Sys_error _ | Unix.Unix_error _ -> ());
        Ok note
    | exception failure when error_text failure <> None ->
        (try Files.remove fresh with Sys_error _ | Unix.Unix_error _ -> ());
        let reason = Option.get (error_text failure) in
        let had_old = Files.kind old <> Files.Nothing in
        (try if had_old then Unix.rename old there with Unix.Unix_error _ -> ());
        Error
          (Printf.sprintf "%s couldn't be installed: %s. %s" name reason
             (if Files.kind there <> Files.Nothing then "The version from before is still there."
              else if had_old then Printf.sprintf "The version from before is in %s. The next ./qubix install puts it back." old
              else "Nothing has changed."))
  in
  try alone change with failure when error_text failure <> None -> Error (Option.get (error_text failure) ^ ".")

(* Takes an app off Home. It moves out first, so Home never finds half of one. Of a link only the link goes. *)
let remove name =
  let there = Filename.concat (folder ()) name in
  let change work =
    tell_repaired (repair work);
    match place name with
    | Free -> Error (name ^ " isn't installed.")
    | Foreign why -> not_ours name why
    | Linked ->
        let target = Unix.readlink there in
        Files.remove there;
        Ok (Printf.sprintf "Uninstalled %s, which was a link. The folder that it led to, %s, is as it was." name target)
    | App ->
        let gone = Filename.concat work ("gone-" ^ name) in
        Unix.rename there gone;
        Files.remove gone;
        Ok (Printf.sprintf "Uninstalled %s." name)
  in
  if not (App.valid_name name) then Error (name ^ " isn't an app name.")
  else if Files.kind there = Files.Nothing && Files.kind (work_folder ()) = Files.Nothing then Error (name ^ " isn't installed.")
  else try alone change with failure when error_text failure <> None -> Error (Option.get (error_text failure) ^ ".")

(* The names of the installed apps, and the folder they are in. Home leaves out a link and a folder without an app.conf
   or a program, and so does this. *)
let apps () =
  let into = folder () in
  if Files.kind (work_folder ()) = Files.Folder then (try tell_repaired (alone repair) with Sys_error _ | Unix.Unix_error _ -> ());
  let complete name =
    let path = Filename.concat into name in
    Files.kind path = Files.Folder && List.for_all (fun file -> Sys.file_exists (Filename.concat path file)) [ "app.conf"; program ]
  in
  let names = if Sys.file_exists into then Array.to_list (Sys.readdir into) else [] in
  (into, List.sort compare (List.filter complete names))
