(* Checkbox: marks an item for inclusion. Mixed means only some of a group are on. *)

let states = [| "Normal"; "Mixed"; "Disabled" |]
let state = ref 0
let checked = ref false
(* Only the Mixed state starts with some of the group on. *)
let mixed = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := "";
        mixed := next = 1
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        (* From mixed, Enter checks everything first. *)
        checked := !mixed || not !checked;
        mixed := false;
        result := if !checked then "Labels included" else "Labels left out");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let muted = !state = 2 in
  Qubix.stroke (Qubix.rect 100 72 16 16) 2 (if muted then theme.wallpaper else theme.main);
  if !mixed then Qubix.fill (Qubix.rect 104 79 8 2) theme.highlight
  else if !checked then Qubix.fill (Qubix.rect 104 76 8 8) (if muted then theme.wallpaper else theme.highlight);
  Qubix.text 126 76 "Include labels" (if muted then theme.wallpaper else theme.name);
  Control.frame context ~title:"Checkbox" ~states ~state:!state ~result:!result ~hints:[ ("ent", "check") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Checkbox";
        category = Demo.Actions;
        file = "checkbox";
        terms = [ "tick"; "mixed"; "indeterminate"; "include" ];
        use_case = "Choose items to include, such as rows to copy.";
        keys = "Enter checks or clears. F/X: Normal, Mixed and Disabled.";
        result = "From Mixed, Enter checks all. A switch changes a setting at once.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
