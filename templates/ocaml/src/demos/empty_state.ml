(* Empty state: what a list says when nothing is in it, and how to get out of it. *)

let names = [| "Settings"; "Files"; "Terminal"; "Network" |]

(* The first match is always the selected one here. *)
let first_match = Qubix.List_state.make ()

let query =
  let field = Qubix.field_open 24 false in
  Qubix.field_set_text field "zz";
  field

(* Whether text contains part, in any case. *)
let contains text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (* As in the other templates, the field takes letters, even with Alt, and Backspace. *)
    if (Qubix.character key <> None && not key.ctrl) || Qubix.is key Qubix.Key.backspace then
      ignore (Qubix.field_key query { key with alt = false });
    Stay
  end

let view () =
  let open Qubix.Ui in
  let text = Qubix.field_text query in
  let found = Array.of_list (List.filter (fun name -> contains name text) (Array.to_list names)) in
  title "Find";
  hints [ ("Bksp", "Clear"); ("Esc", "Back") ];
  add (input query "~$");
  add
    (if found <> [||] then list first_match found
     else empty_state "No app has this in its name." ~detail:"Say what is missing and how to fix it: Backspace clears the filter.")

let demo =
  Demo.of_view
    {
      name = "Empty State";
      category = Widgets;
      kind = Component;
      file = "empty_state";
      api = [ "ui.emptyState"; "ui.list"; "ListState" ];
      terms = [ "empty"; "no results"; "nothing found" ];
      use_case = "A list with nothing to show still explains itself and offers the way back.";
      keys = "Backspace clears the filter and the list returns. Type to empty it again.";
      result = "The message replaces the rows. The text field keeps what you typed.";
    }
    ~handle_key view
