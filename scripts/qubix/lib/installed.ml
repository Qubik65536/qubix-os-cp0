(* The apps folder of the emulator: what is installed there, and installing, replacing and removing an app so that
   the last version that worked is never lost, and nothing goes that isn't an app. *)

let ( let* ) = Result.bind

(* The home folder of the user: HOME, else USERPROFILE on Windows. A relative path would be another folder for each program,
   so it counts as none, as in kit/paths.zig. *)
let home () =
  List.filter_map Sys.getenv_opt ("HOME" :: (if Sys.win32 then [ "USERPROFILE" ] else []))
  |> List.find_opt (fun path -> path <> "" && not (Filename.is_relative path))

(* Where installed apps live, for Qubix OS in the emulator: QUBIX_APPS, or the same folder as
   on the device. *)
let folder () =
  match (Sys.getenv_opt "QUBIX_APPS", home ()) with
  | Some folder, _ when folder <> "" -> folder
  | _, Some home -> List.fold_left Filename.concat home [ ".local"; "share"; "qubix"; "apps" ]
  | _, None -> failwith "There is no folder for installed apps, as HOME isn't the whole path of a folder. Set HOME or QUBIX_APPS."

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

(* Two apps folders side by side, such as apps and apps-try, share the folder beside them. So a note tells which of them a
   waiting version is from. An older version of this command wrote none, and takes the note for something half made. *)
let note work name = Filename.concat work ("for-" ^ name)
let is_from_here work name = Files.kind (note work name) = Files.File && Files.read (note work name) = Filename.basename (folder ())

let error_text = function
  | Sys_error text -> Some text
  | Unix.Unix_error (code, _, path) -> Some (if path = "" then Unix.error_message code else path ^ ": " ^ Unix.error_message code)
  | _ -> None

(* What keeps Home from starting the app in a folder whose app.conf names it, or None for a complete app. The Store, Home
   and the script for the device ask the same. Windows has no permission to run a file. *)
let damage path =
  let program = Filename.concat path program in
  let size = (Unix.lstat (Filename.concat path "app.conf")).st_size in
  if size > App.max_conf then Some (Printf.sprintf "Its app.conf has %d bytes, and Qubix OS reads %d at most." size App.max_conf)
  else
    match Files.kind program with
    | Nothing -> Some "Its program is missing."
    | Folder | Link | Other -> Some "Something else is in the place of its program."
    | File ->
        let found = Unix.lstat program in
        if found.st_size = 0 then Some "Its program is empty."
        else if (not Sys.win32) && found.st_perm land 0o100 = 0 then Some "Its program may not be run."
        else None

(* What is at an app's place in the apps folder. A damaged app is one to repair or to remove, and never takes the place of
   a version that works. *)
type place = Free | App | Damaged of string | Linked | Foreign of string

(* What a folder is, for an app with this name. *)
let place_at path name =
  try
    match Files.kind path with
    | Files.Nothing -> Free
    | Link -> Linked
    | File -> Foreign "It is a file."
    | Other -> Foreign "It isn't a folder."
    | Folder -> (
        let conf = Filename.concat path "app.conf" in
        match Files.kind conf with
        | File -> (
            match App.name_in conf with
            | Some found when found = name -> ( match damage path with None -> App | Some why -> Damaged why)
            | Some found -> Foreign (Printf.sprintf "Its app.conf names %s." found)
            | None -> Foreign "Its app.conf has no name.")
        | Link -> Foreign "Its app.conf is a link to another file."
        | Nothing | Folder | Other -> Foreign "It has no app.conf.")
  with Sys_error _ | Unix.Unix_error _ -> Foreign "It can't be read."

let place name = place_at (Filename.concat (folder ()) name) name

(* Home shows this many installed apps, as in system/apps.zig. The script for the device has the same number. *)
let room = 96

(* [flag] is " --device" for the apps on the device. *)
let home_full ?(flag = "") name =
  Printf.sprintf "Home is full, so %s wasn't installed. It shows up to %d installed apps. Take one away with ./qubix uninstall%s, and try again. ./qubix apps%s lists them."
    name room flag flag

(* Whether Home has a place for the app. A complete version of it has one already, while a link or a damaged one has none. An app
   with a name in [of_system] doesn't count, as Home shows the one of Qubix OS. *)
let check_room ~of_system name =
  let is_other app = app <> name && (not (List.mem app of_system)) && place app = App in
  let names = try Array.to_list (Sys.readdir (folder ())) with Sys_error _ -> [] in
  if place name = App || List.length (List.filter is_other names) < room then Ok () else Error (home_full name)

let not_ours name why =
  Error
    (Printf.sprintf "%s isn't the app %s, so nothing has changed. %s Move it to another place, or delete it yourself, and try again."
       (Filename.concat (folder ()) name) name why)

(* Only one ./qubix at a time changes the apps folder. The lock ends with the program, however that ends. *)
let alone act =
  let work = work_folder () in
  Files.make_folder work;
  (* Much of what is in it is deleted, so it must not lead to someone's own folder. *)
  if Files.kind work <> Files.Folder then raise (Sys_error (work ^ " is no folder"));
  let lock = Unix.openfile (Filename.concat work "lock") [ Unix.O_RDWR; Unix.O_CREAT; Unix.O_CLOEXEC ] 0o644 in
  Fun.protect
    ~finally:(fun () -> Unix.close lock)
    (fun () ->
      Unix.lockf lock Unix.F_LOCK 0;
      act work)

let old_version work name = Filename.concat work ("old-" ^ name)

(* Finishes what an interrupted command left, and tells of it. A version that was being replaced comes back if its place
   in its own folder is empty, and goes if the complete app is there. It waits if another folder has to take it back, if that
   isn't known, or if something else or a damaged app has its place. What was half made or on its way out goes. *)
let repair work =
  let names = List.sort compare (Array.to_list (Sys.readdir work)) in
  let after prefix name =
    if String.starts_with ~prefix name then Some (String.sub name (String.length prefix) (String.length name - String.length prefix)) else None
  in
  let forget app = Files.remove (note work app) in
  let bring_back app =
    let old = old_version work app in
    let waits why = Printf.eprintf "The last change of %s was interrupted, and the version from before waits in %s: %s\n%!" app old why in
    if is_from_here work app then
      match place app with
      | Free ->
          Files.make_folder (folder ());
          Unix.rename old (Filename.concat (folder ()) app);
          forget app;
          Printf.eprintf "The last change of %s was interrupted. The version from before is back.\n%!" app
      | App ->
          Files.remove old;
          forget app
      | Damaged why -> waits (Printf.sprintf "the one in %s is damaged. %s ./qubix uninstall %s takes that one away and puts this one back." (folder ()) why app)
      | Linked | Foreign _ -> waits (Printf.sprintf "something else is at %s. Move that away, and the next command puts it back." (Filename.concat (folder ()) app))
    else if Files.kind (note work app) = Files.Nothing then
      waits "it isn't known which apps folder it is from. Move it there yourself, or delete it."
  in
  List.iter (fun name -> if after "new-" name <> None || after "gone-" name <> None then Files.remove (Filename.concat work name)) names;
  List.iter (fun name -> match after "old-" name with Some app when App.valid_name app -> bring_back app | _ -> ()) names;
  (* A note without its version is from just before or just after the move. *)
  List.iter (fun name -> match after "for-" name with Some app when Files.kind (old_version work app) = Files.Nothing -> forget app | _ -> ()) names

(* Puts a new version of an app in place of the one that is there. [fill] makes it in an empty folder first. The old
   one comes back if anything fails, and if the new one isn't complete. Returns a note about a link that was there.
   [of_system] has the names that Qubix OS uses itself. *)
let replace ?(rename = Unix.rename) ?(of_system = []) name fill =
  let there = Filename.concat (folder ()) name in
  let change work =
    repair work;
    let before = place name in
    let* said =
      match before with
      | Foreign why -> not_ours name why
      | Linked -> Ok (Printf.sprintf " It takes the place of a link. The folder that the link led to, %s, is as it was." (Unix.readlink there))
      | Free | App | Damaged _ -> Ok ""
    in
    let* () = check_room ~of_system name in
    let fresh = Filename.concat work ("new-" ^ name) and old = old_version work name in
    let is_waiting = Files.kind old <> Files.Nothing in
    (* A version that waits for its place stays until the new one is there. The damaged one has another place to go to. *)
    let aside = match before with Damaged _ when is_waiting && is_from_here work name -> Filename.concat work ("gone-" ^ name) | _ -> old in
    let* () =
      if before = Free || (not is_waiting) || aside <> old then Ok ()
      else if is_from_here work name || Files.kind (note work name) = Files.Nothing then
        Error (Printf.sprintf "%s wasn't installed, as an older version of it still waits in %s. Move that away or delete it, and try again." name old)
      else
        let its_folder = Filename.concat (Filename.dirname (folder ())) (Files.read (note work name)) in
        Error
          (Printf.sprintf "%s wasn't installed, as its version for another apps folder still waits in %s. QUBIX_APPS=%s ./qubix apps puts that one back." name old
             (Filename.quote its_folder))
    in
    let moved = ref false in
    match
      Files.make_folder fresh;
      fill fresh;
      (match place_at fresh name with
      | App -> ()
      | Damaged why | Foreign why -> raise (Sys_error ("the new version isn't complete. " ^ why))
      | Free | Linked -> raise (Sys_error "the new version isn't there."));
      Files.make_folder (folder ());
      (* The Store or the user may have put something there meanwhile. *)
      if place name <> before then raise (Sys_error ("something else is at " ^ there ^ " now."));
      if before <> Free then begin
        if aside = old then Files.write (note work name) (Filename.basename (folder ()));
        rename there aside;
        moved := true
      end;
      rename fresh there
    with
    | () ->
        (* The app is installed. What can't be deleted now goes with the next change. *)
        (try
           if !moved then begin
             Files.remove aside;
             Files.remove old;
             Files.remove (note work name)
           end
         with Sys_error _ | Unix.Unix_error _ -> ());
        Ok said
    | exception failure when error_text failure <> None ->
        (try Files.remove fresh with Sys_error _ | Unix.Unix_error _ -> ());
        let reason = Option.get (error_text failure) in
        (try if !moved then Unix.rename aside there with Unix.Unix_error _ -> ());
        (try if Files.kind old = Files.Nothing then Files.remove (note work name) with Sys_error _ | Unix.Unix_error _ -> ());
        Error
          (Printf.sprintf "%s couldn't be installed: %s %s" name (if String.ends_with ~suffix:"." reason then reason else reason ^ ".")
             (if Files.kind there <> Files.Nothing then "The version from before is still there."
              else if !moved then Printf.sprintf "The version from before is in %s. The next ./qubix install puts it back." aside
              else "Nothing has changed."))
  in
  try alone change with failure when error_text failure <> None -> Error (Option.get (error_text failure) ^ ".")

(* Takes an app off Home. It moves out first, so Home never finds half of one. Of a link only the link goes. A version that
   waited for the place of a damaged one comes back. *)
let remove name =
  let there = Filename.concat (folder ()) name in
  let change work =
    repair work;
    match place name with
    | Free -> Error (name ^ " isn't installed.")
    | Foreign why -> not_ours name why
    | Linked ->
        let target = Unix.readlink there in
        Files.remove there;
        Ok (Printf.sprintf "Uninstalled %s, which was a link. The folder that it led to, %s, is as it was." name target)
    | (App | Damaged _) as before ->
        let gone = Filename.concat work ("gone-" ^ name) in
        Unix.rename there gone;
        Files.remove gone;
        if before <> App then repair work;
        Ok (Printf.sprintf "Uninstalled %s.%s" name (if place name = Free then "" else " It was damaged. The version from before is there now."))
  in
  if not (App.valid_name name) then Error (name ^ " isn't an app name.")
  else if Files.kind there = Files.Nothing && Files.kind (work_folder ()) = Files.Nothing then Error (name ^ " isn't installed.")
  else try alone change with failure when error_text failure <> None -> Error (Option.get (error_text failure) ^ ".")

(* The names of the installed apps, and the folder they are in. Home leaves out a link and an app that isn't complete, and
   so does this, but it tells of a damaged one. *)
let apps () =
  let into = folder () in
  if Files.kind (work_folder ()) = Files.Folder then (try alone repair with Sys_error _ | Unix.Unix_error _ -> ());
  let complete name =
    match place name with
    | App -> true
    | Damaged why ->
        Printf.eprintf "%s is damaged, so Home leaves it out. %s Install it again, or take it away with ./qubix uninstall %s.\n%!" name why name;
        false
    | Free | Linked | Foreign _ -> false
  in
  let names = if Sys.file_exists into then List.sort compare (Array.to_list (Sys.readdir into)) else [] in
  (into, List.filter complete names)
