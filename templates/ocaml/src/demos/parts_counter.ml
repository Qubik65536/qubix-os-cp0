(* Parts counter: a small app. Count three kinds of parts and reset with a confirmation. *)

let parts = [| "Screws"; "Washers"; "Nuts" |]

(* The question has one answer; Esc keeps the counts. *)
let reset_focus = Qubix.Tabs_state.make ()

let counts = [| 4; 2; 1 |]
let rows = Qubix.List_state.make ~wrap:true ()
let confirming = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if !confirming then begin
    if Qubix.is key Qubix.Key.enter then Array.fill counts 0 (Array.length counts) 0;
    if Qubix.is key Qubix.Key.enter || Qubix.is key Qubix.Key.esc then confirming := false;
    Stay
  end
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.backspace then confirming := true;
    let index = rows.selected in
    (match Qubix.nav key with
    | Some (Up | Down) -> ignore (Qubix.List_state.handle_key rows key (Array.length parts))
    | Some Left -> counts.(index) <- max 0 (counts.(index) - 1)
    | Some Right -> counts.(index) <- min 999 (counts.(index) + 1)
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  title "parts";
  hints
    (if !confirming then [ ("ent", "reset"); ("esc", "keep") ] else [ ("f/x", "part"); ("z/c", "-/+"); ("bksp", "reset") ]);
  let items = Array.mapi (fun index name -> item name ~value:(string_of_int counts.(index))) parts in
  add (list_items rows items);
  add (text (Printf.sprintf "%d parts in total" (Array.fold_left ( + ) 0 counts)) |> padding Small);
  if !confirming then dialog "Reset all counts?" [| "Reset" |] reset_focus

let demo =
  Demo.of_view
    {
      name = "Parts counter";
      category = Recipes;
      kind = Recipe;
      file = "parts_counter";
      api = [ "ui.list"; "ListState"; "ui.dialog" ];
      terms = [ "counter"; "confirm"; "inventory" ];
      use_case = "A list, values that change in place, and a question before losing data.";
      keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.";
      result = "Cancelling keeps every count. The total follows each change.";
    }
    ~handle_key view
