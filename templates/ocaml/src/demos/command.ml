(* Command: find an action by typing part of its name. *)

let states = [| "Normal"; "No matches"; "Disabled" |]
let commands = [| "Open Editor"; "Open Files"; "Open Terminal" |]
let state = ref 0
let focus = ref 0
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None when !state = 1 -> result := "Nothing to run"
    | None ->
        focus := Control.cycle !focus (Array.length commands) key;
        result := if Qubix.is key Qubix.Key.enter then "Ran " ^ commands.(!focus) else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text_field (Qubix.rect 4 44 312 20) ">" (if !state = 1 then "xyz" else "open");
  if !state = 1 then ignore (Ui.paragraph 74 "No command matches xyz. Backspace widens the search." theme.text)
  else
    Array.iteri
      (fun index command -> Qubix.list_item (Qubix.rect 4 (66 + (index * 20)) 312 20) Qubix.Icon.none command (index = !focus && !state <> 2))
      commands;
  Control.frame context ~title:"Command" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "run") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Command";
        category = Demo.Navigation;
        file = "command";
        terms = [ "command palette"; "quick action"; "run" ];
        use_case = "Reach any action by name, without menus.";
        keys = "Z/C moves, Enter runs. F/X: Normal, No matches and Disabled.";
        result = "With no match, a hint says how to widen the search.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
