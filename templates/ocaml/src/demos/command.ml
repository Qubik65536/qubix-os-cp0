(* Command: find an action by typing part of its name, and run the one selected. *)

type state = Normal | Disabled

let control = Control.make [| (Normal, "Normal"); (Disabled, "Disabled") |]
let commands = [| "Open Editor"; "Open Files"; "Open Terminal" |]

(* Whether part occurs in text, whatever the case of its letters. *)
let contains text part =
  let text = String.lowercase_ascii text and part = String.lowercase_ascii part in
  let rec from index = index + String.length part <= String.length text && (String.sub text index (String.length part) = part || from (index + 1)) in
  from 0

(* Letters type here, so only the arrows move through the matches. *)
let query = Qubix.field_open 24 false

let focus = Qubix.Tabs_state.make ~vertical:true ()

(* The commands whose name contains the query. *)
let matching () =
  let typed = Qubix.field_text query in
  Array.of_list (List.filter (fun command -> contains command typed) (Array.to_list commands))

(* Enter runs the selected match, and the arrows move through them. *)
let act key =
  let found = matching () in
  if found = [||] then control.result <- "Nothing to run"
  else begin
    (match Ui.arrow key with
    | Some Ui.Up -> focus.selected <- max 0 (focus.selected - 1)
    | Some Ui.Down -> focus.selected <- min (focus.selected + 1) (Array.length found - 1)
    | _ -> ());
    control.result <- (if Qubix.is key Qubix.Key.enter then "Ran " ^ found.(focus.selected) else "")
  end

(* The field gets every key first, releases too, as Pinyin needs. A changed query starts again at
   the first match. *)
let handle_key key : Demo.reply =
  match if Control.disabled control then Qubix.Ignored else Qubix.field_key query key with
  | Changed ->
      focus.selected <- 0;
      control.result <- "";
      Stay
  | Used -> Stay
  | Ignored -> (
      match Control.handle_key key with
      | Some reply -> reply
      | None ->
          if (Qubix.is key Qubix.Key.enter || Ui.arrow key <> None) && not (Control.refused control) then act key;
          Stay)

let view () =
  let open Qubix.Ui in
  let found = matching () in
  let hints = if found = [||] then [] else [ ("fn+f/x", "move"); ("ent", "run") ] in
  column () |> fill_width |> gap (Px screen_gap) |> disabled (Control.disabled control)
  |> children
       [
         input query ">";
         (if found = [||] then empty_state "No command matches." ~detail:"Backspace widens the search." else menu focus found);
       ]
  |> Control.view control ~hints

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Command";
      category = Navigation;
      kind = Recipe;
      file = "command";
      api = [ "TextField"; "ui.input"; "ui.menu"; "ui.emptyState" ];
      terms = [ "command palette"; "quick action"; "run" ];
      use_case = "Reach any action by its name.";
      keys = "Type to filter. Fn+F/X moves, Enter runs.";
      result = "Type xyz for none; Backspace brings matches back.";
    }
    ~handle_key view
