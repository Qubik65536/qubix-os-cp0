(* Tree: folders that open in place, with empty folders shown as empty. *)

type state = Normal | Empty_folder | Disabled

let control = Control.make [| (Normal, "Normal"); (Empty_folder, "Empty Folder"); (Disabled, "Disabled") |]
let folders = [| "src"; "docs" |]
let opened = [| true; false |]

(* Four rows show; the list scrolls to the others. *)
let selection = Qubix.List_state.make ~rows:4 ()

(* The visible rows: folders, and the files of open ones, indented. *)
let rows () =
  let files = [| [ "  main.zig"; "  ui.zig" ]; (if Control.state control = Empty_folder then [ "  (Empty)" ] else [ "  guide.md" ]) |] in
  let folder index name = name :: (if opened.(index) then files.(index) else []) in
  Array.of_list (List.concat (Array.to_list (Array.mapi folder folders)))

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts_on_rows key && not (Control.refused control) then begin
        let shown = rows () in
        selection.selected <- Control.cycle_rows selection.selected (Array.length shown) key;
        if Qubix.is key Qubix.Key.enter && shown.(selection.selected).[0] <> ' ' then begin
          let folder = if shown.(selection.selected) = folders.(0) then 0 else 1 in
          opened.(folder) <- not opened.(folder);
          (* Closing a folder keeps the selection on the list. *)
          Qubix.List_state.clamp selection (Array.length (rows ()))
        end
      end;
      Stay

let view () =
  Qubix.Ui.list selection (rows ()) ~compact:true ~disabled:(Control.disabled control)
  |> Qubix.Ui.fill_width
  |> Control.view control ~hints:[ ("F/X", "Move"); ("Ent", "Open") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Tree";
      category = Data;
      kind = Recipe;
      file = "tree";
      api = [ "ui.list"; "ListState" ];
      terms = [ "folders"; "hierarchy"; "outline"; "files" ];
      use_case = "Show things in things, as folders.";
      keys = "F/X moves, Enter opens or closes a folder.";
      result = "An empty folder says so instead of showing nothing.";
    }
    ~handle_key view
