(* Parts counter: a small app. Count three kinds of parts and reset with a confirmation. *)

let parts = [| "Screws"; "Washers"; "Nuts" |]
let counts = [| 4; 2; 1 |]
let selected = ref 0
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
    let count = Array.length parts in
    (match Ui.direction key with
    | Some Ui.Up -> selected := (!selected + count - 1) mod count
    | Some Ui.Down -> selected := (!selected + 1) mod count
    | Some Ui.Left -> counts.(!selected) <- max 0 (counts.(!selected) - 1)
    | Some Ui.Right -> counts.(!selected) <- min (counts.(!selected) + 1) 999
    | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index name ->
      let rect = Qubix.rect 4 (22 + (index * 26)) 312 26 in
      let chosen = index = !selected in
      Qubix.list_item rect Qubix.Icon.none name chosen;
      Qubix.text_right 304 (rect.y + 9) (string_of_int counts.(index)) (if chosen && theme.selected_fill then theme.text_on_main else theme.name))
    parts;
  Qubix.text Ui.left 110 (Printf.sprintf "%d parts in total" (Array.fold_left ( + ) 0 counts)) theme.text;
  if !confirming then begin
    let box = Qubix.rect 40 40 240 60 in
    Qubix.fill box theme.tile;
    Qubix.stroke box 1 theme.highlight;
    Qubix.text 56 56 "Reset all counts?" theme.name;
    Qubix.text 56 76 "Enter resets. Esc keeps." theme.text
  end;
  Qubix.title_bar "parts";
  Qubix.hint_bar
    (if !confirming then [ ("ent", "reset"); ("esc", "keep") ] else [ ("f/x", "part"); ("z/c", "-/+"); ("bksp", "reset") ])
    0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Parts counter";
        category = Demo.Recipes;
        file = "parts_counter";
        terms = [ "counter"; "confirm"; "list"; "inventory" ];
        use_case = "A list, values that change in place, and a question before losing data.";
        keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.";
        result = "Cancelling keeps every count. The total follows each change.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
