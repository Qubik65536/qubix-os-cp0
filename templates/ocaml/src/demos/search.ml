(* Search: an inventory you narrow by typing, with counts and an empty state. *)

let items = [ ("M3 screw", 120); ("M3 nut", 80); ("M3 washer", 64); ("LoRa antenna", 2); ("USB-C cable", 3); ("SD card", 5) ]
let rows = 4
let capacity = 20
let query = ref ""
let selected = ref 0

let contains text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

let matches () = List.filter (fun (name, _) -> contains name !query) items
let add character = if String.length !query < capacity then query := !query ^ String.make 1 character

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else
    match Qubix.character key with
    | Some character ->
        if String.length !query < capacity && not key.ctrl then begin
          add character;
          selected := 0
        end;
        Stay
    | None ->
        if Qubix.is key Qubix.Key.esc then Leave
        else begin
          if Qubix.is key Qubix.Key.space then begin
            if String.length !query < capacity then selected := 0;
            add ' '
          end
          else if Qubix.is key Qubix.Key.backspace then begin
            if !query <> "" then query := String.sub !query 0 (String.length !query - 1);
            selected := 0
          end
          else if Qubix.is key Qubix.Key.up then selected := max 0 (!selected - 1)
          else if Qubix.is key Qubix.Key.down then (if !selected + 1 < List.length (matches ()) then incr selected);
          Stay
        end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text_field (Qubix.rect 4 22 312 23) "~$" !query;
  let found = matches () in
  let first = max 0 (!selected + 1 - rows) in
  List.iteri
    (fun position (name, count) ->
      if position >= first && position < first + rows then begin
        let rect = Qubix.rect 4 (48 + ((position - first) * 26)) 312 26 in
        let chosen = position = !selected in
        Qubix.list_item rect Qubix.Icon.none name chosen;
        Qubix.text_right 304 (rect.y + 9) (string_of_int count) (if chosen && theme.selected_fill then theme.text_on_main else theme.name)
      end)
    found;
  if found = [] then Qubix.text 12 58 "nothing in stock by that name" theme.text;
  Qubix.title_bar "stock";
  Qubix.hint_bar [ ("fn+f/x", "move"); ("bksp", "delete"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Search";
        category = Demo.Recipes;
        file = "search";
        terms = [ "filter"; "inventory"; "stock"; "find" ];
        use_case = "Text entry, a list and an empty state together: find a part in stock.";
        keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.";
        result = "Counts stay aligned on the right. No match says so in plain words.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
