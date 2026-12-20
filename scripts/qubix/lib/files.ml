(* Files and folders: reading, writing, copying a template and relative paths. *)

let read path = In_channel.with_open_bin path In_channel.input_all

let write path text = Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel text)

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

let rec remove path =
  if Sys.is_directory path then begin
    Array.iter (fun name -> remove (Filename.concat path name)) (Sys.readdir path);
    Sys.rmdir path
  end
  else Sys.remove path

let parts path = String.split_on_char '/' path |> List.filter (fun part -> part <> "" && part <> ".")

(* The path from the folder [from] to [target]. Both must exist. *)
let relative ~from target =
  let rec drop_common a b =
    match (a, b) with x :: a', y :: b' when x = y -> drop_common a' b' | _ -> (a, b)
  in
  let up, down = drop_common (parts (Unix.realpath from)) (parts (Unix.realpath target)) in
  match List.map (fun _ -> "..") up @ down with [] -> "." | all -> String.concat "/" all
