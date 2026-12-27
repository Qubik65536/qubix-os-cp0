(* Files and folders: reading, writing, copying a template and relative paths. *)

(* Opening a pipe waits for whoever writes into it, so this waits for nobody and takes only a regular file. *)
let with_file path act =
  In_channel.with_open_gen [ Open_rdonly; Open_binary; Open_nonblock ] 0 path (fun channel ->
      if (Unix.fstat (Unix.descr_of_in_channel channel)).st_kind <> Unix.S_REG then raise (Sys_error (path ^ ": Not a regular file"));
      act channel)

let read path = with_file path In_channel.input_all

(* The first bytes of a file, [most] of them or all that it has. *)
let read_start ~most path =
  with_file path (fun channel ->
      let length = min most (Int64.to_int (In_channel.length channel)) in
      Option.value (In_channel.really_input_string channel length) ~default:"")

(* Flushed here, as closing the file would keep quiet about a full disk. *)
let write path text =
  Out_channel.with_open_bin path (fun channel ->
      Out_channel.output_string channel text;
      Out_channel.flush channel)

type kind = Nothing | File | Folder | Link | Other

(* What is at a path itself: a symbolic link isn't followed. Other is a pipe, a socket or a device. *)
let kind path =
  match (Unix.lstat path).st_kind with
  | Unix.S_LNK -> Link
  | Unix.S_DIR -> Folder
  | Unix.S_REG -> File
  | _ -> Other
  | exception Unix.Unix_error ((Unix.ENOENT | Unix.ENOTDIR), _, _) -> Nothing

let rec make_folder path =
  if not (Sys.file_exists path) then begin
    make_folder (Filename.dirname path);
    Sys.mkdir path 0o755
  end

(* Build output and caches stay behind when a template is copied. *)
let skipped = [ "zig-out"; ".zig-cache"; "_build"; "target"; "build"; ".DS_Store" ]

(* Copies a folder. [change] gets the path inside the template and the text, and returns the text to write. *)
let copy_tree ~source ~destination ~change =
  let rec copy relative =
    let from = Filename.concat source relative and into = Filename.concat destination relative in
    if Sys.is_directory from then begin
      make_folder into;
      Sys.readdir from |> Array.to_list |> List.sort compare
      |> List.filter (fun name -> not (List.mem name skipped))
      |> List.iter (fun name -> copy (if relative = "" then name else Filename.concat relative name))
    end
    else write into (change relative (read from))
  in
  copy ""

(* Deletes a file, or a folder with all that is in it. Of a symbolic link only the link itself goes, never what it
   leads to. *)
let rec remove path =
  match kind path with
  | Nothing -> ()
  | File | Link | Other -> Sys.remove path
  | Folder ->
      Array.iter (fun name -> remove (Filename.concat path name)) (Sys.readdir path);
      Sys.rmdir path

let parts path = String.split_on_char '/' path |> List.filter (fun part -> part <> "" && part <> ".")

(* The path from the folder [from] to [target]. Both must exist. *)
let relative ~from target =
  let rec drop_common a b =
    match (a, b) with x :: a', y :: b' when x = y -> drop_common a' b' | _ -> (a, b)
  in
  let up, down = drop_common (parts (Unix.realpath from)) (parts (Unix.realpath target)) in
  match List.map (fun _ -> "..") up @ down with [] -> "." | all -> String.concat "/" all
