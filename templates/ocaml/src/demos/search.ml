(* Search: an inventory you narrow by typing, with counts and an empty state. *)

(* Each part and how many are in stock. *)
let items =
  [| ("M3 screw", 120); ("M3 nut", 80); ("M3 washer", 64); ("LoRa antenna", 2); ("USB-C cable", 3); ("SD card", 5) |]

let query = Qubix.field_open 20 false

(* Four rows show. Letters type, so only the arrows move. *)
let rows = Qubix.List_state.make ~rows:4 ~typing:true ()

(* Whether part occurs in text, in any case. *)
let contains text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let rec from index = index + String.length part <= String.length text && (String.sub text index (String.length part) = part || from (index + 1)) in
  from 0

let matches () =
  let query = Qubix.field_text query in
  Array.of_list (List.filter (fun (name, _) -> contains name query) (Array.to_list items))

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if (Qubix.character key <> None && not key.ctrl) || Qubix.is key Qubix.Key.space || Qubix.is key Qubix.Key.backspace then begin
    (* The field takes characters, even with Alt, Space and Backspace. A new query starts at
       the first match. *)
    if Qubix.field_key query { key with alt = false } = Changed || Qubix.is key Qubix.Key.backspace then rows.selected <- 0;
    Stay
  end
  else
    match Qubix.List_state.handle_key rows key (Array.length (matches ())) with Some Cancel -> Leave | _ -> Stay

let view () =
  let open Qubix.Ui in
  title "stock";
  hints [ ("fn+f/x", "move"); ("bksp", "delete"); ("esc", "back") ];
  let found = matches () in
  (* Counts sit at the right end of each row. *)
  let shown = Array.map (fun (name, count) -> item name ~value:(string_of_int count)) found in
  add (input query "~$");
  add (if found <> [||] then list_items rows shown else empty_state "nothing in stock by that name")

let demo =
  Demo.of_view
    {
      name = "Search";
      category = Recipes;
      file = "search";
      terms = [ "filter"; "inventory"; "stock"; "find" ];
      use_case = "Text entry, a list and an empty state together: find a part in stock.";
      keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.";
      result = "Counts stay aligned on the right. No match says so in plain words.";
    }
    ~handle_key view
