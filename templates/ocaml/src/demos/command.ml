(* Command: find an action by typing part of its name. *)

type state = Normal | No_matches | Disabled

let control = Control.make [| (Normal, "Normal"); (No_matches, "No matches"); (Disabled, "Disabled") |]
let commands = [| "Open Editor"; "Open Files"; "Open Terminal" |]

let search text =
  let field = Qubix.field_open 24 false in
  Qubix.field_set_text field text;
  field

(* What was typed, in each state. The demo shows a search; the letters stay free. *)
let query = search "open"
let nothing = search "xyz"
let focus = Qubix.Tabs_state.make ()

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts key && not (Control.refused control) then
        if Control.state control = No_matches then control.result <- "Nothing to run"
        else begin
          ignore (Qubix.Tabs_state.handle_key focus key (Array.length commands));
          control.result <- (if Qubix.is key Qubix.Key.enter then "Ran " ^ commands.(focus.selected) else "")
        end;
      Stay

let view () =
  let open Qubix.Ui in
  let empty = Control.state control = No_matches in
  column () |> fill_width |> gap (Px screen_gap) |> disabled (Control.disabled control)
  |> children
       [
         input (if empty then nothing else query) ">";
         (if empty then empty_state "No command matches xyz." ~detail:"Backspace widens the search." else menu focus commands);
       ]
  |> Control.view control ~hints:[ ("z/c", "move"); ("ent", "run") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Command";
      category = Navigation;
      kind = Recipe;
      file = "command";
      api = [ "TextField"; "ui.input"; "ui.menu"; "ui.emptyState" ];
      terms = [ "command palette"; "quick action"; "run" ];
      use_case = "Reach any action by name, without menus.";
      keys = "Z/C moves, Enter runs.";
      result = "With no match, a hint says how to widen the search.";
    }
    ~handle_key view
