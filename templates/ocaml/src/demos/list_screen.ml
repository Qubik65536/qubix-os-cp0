(* List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter. *)

let names = [| "Settings"; "Files"; "Terminal"; "Network"; "SSH"; "Keyboard"; "GPS"; "Messages"; "Listener"; "NFC" |]
let query = Qubix.field_open 24 false

(* Four rows show. Letters type, so only the arrows move. *)
let rows = Qubix.List_state.make ~rows:4 ~typing:true ()

let opened = ref None

(* Where part first occurs in text, in any case. *)
let find text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let n = String.length text and m = String.length part in
  let rec from i = if i + m > n then None else if String.sub text i m = part then Some i else from (i + 1) in
  from 0

(* The names that contain the query. Names that start with it come first. *)
let matches () =
  let query = Qubix.field_text query in
  let at_start, inside = List.partition (fun name -> find name query = Some 0) (Array.to_list names) in
  Array.of_list (at_start @ List.filter (fun name -> find name query <> None) inside)

(* The field gets every key first, releases too, as in the catalogue's search. The keys it leaves
   move through what it found. *)
let handle_key (key : Qubix.key) : Demo.reply =
  if !opened <> None then begin
    if key.down && (not key.repeat) && Qubix.is key Qubix.Key.esc then opened := None;
    Stay
  end
  else
    match Qubix.field_key query key with
    | Changed ->
        rows.selected <- 0;
        Stay
    | Used -> Stay
    | Ignored -> (
        let found = matches () in
        match Qubix.List_state.handle_key rows key (Array.length found) with
        | Some (Confirm index) ->
            opened := Some found.(index);
            Stay
        | Some Cancel -> Leave
        | Some (Select _) | None -> Stay)

let view () =
  let open Qubix.Ui in
  match !opened with
  | Some name ->
      title name;
      hint "Esc" "Back";
      text "This is a placeholder. Esc returns with the query and the selection kept." |> wrap |> color Name |> padding Medium |> add
  | None ->
      let found = matches () in
      title "Find";
      hints [ ("Ent", "Open"); ("Fn+F/X", "Move"); ("Esc", "Back") ];
      add (input query "~$");
      add (if found <> [||] then list rows found else empty_state "No app has this in its name.")

let demo =
  Demo.of_view
    {
      name = "List";
      category = Widgets;
      kind = Component;
      file = "list_screen";
      api = [ "ui.list"; "ListState"; "ui.input"; "TextField" ];
      terms = [ "drawListItem"; "drawTextField"; "search"; "filter" ];
      use_case = "Narrow down a long list by typing, as in Search.";
      keys = "Type to filter; letters type, so Fn+F/X move. Enter opens.";
      result = "Names that start with the text come first. The fifth match scrolls into view.";
    }
    ~handle_key view
