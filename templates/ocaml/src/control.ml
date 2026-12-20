(* What the proposed controls share: states along the top that F/X steps through, a line for
   the result of the last action, and the hint bar. *)

(* What a key does in the Disabled state, which every control has. *)
let disabled_result = "Disabled: no change"

(* F/X, or Fn with them, moves to the previous or next state. Returns the new state, if any. *)
let change_state state count key =
  match Ui.direction key with
  | Some Ui.Up -> Some ((state + count - 1) mod count)
  | Some Ui.Down -> Some ((state + 1) mod count)
  | _ -> None

(* Z/C, or Fn with them, as -1 or +1. Anything else is 0. *)
let step key = match Ui.direction key with Some Ui.Left -> -1 | Some Ui.Right -> 1 | _ -> 0
let acts key = Qubix.is key Qubix.Key.enter || step key <> 0
let cycle index count key = (index + step key + count) mod count
let adjust value amount low high key = max low (min high (value + (step key * amount)))

(* The width that the hint bar uses for some hints. *)
let hint_width hints =
  List.fold_left (fun width (key, action) -> width + Qubix.text_width key + 8 + 5 + Qubix.text_width action + 10) 4 hints

(* The control's own keys, then F/X for the state and Fn+H for the guide while they fit. *)
let hints_for own =
  let own = List.filteri (fun index _ -> index < 3) own in
  List.fold_left
    (fun hints extra ->
      let longer = hints @ [ extra ] in
      if hint_width longer > Qubix.width then hints else longer)
    own
    [ ("f/x", "state"); ("fn+h", "help") ]

(* A labelled box for buttons and fields, centred across the screen. *)
let box (theme : Qubix.theme) y width label ~filled ~muted =
  let rect = Qubix.rect (160 - (width / 2)) y width 24 in
  Qubix.fill rect (if filled && not muted then theme.main else theme.tile);
  Qubix.corners rect 4 (if muted then theme.wallpaper else theme.highlight);
  let color = if muted then theme.wallpaper else if filled then theme.text_on_main else theme.name in
  Qubix.text (rect.x + ((width - Qubix.text_width label) / 2)) (y + 8) label color

(* Draws everything around the control: its title, states, result and hints. *)
let frame (context : Qubix.context) ~title ~states ~state ~result ~hints =
  let theme = context.theme in
  let width = 312 / Array.length states in
  Array.iteri
    (fun index name ->
      let rect = Qubix.rect (4 + (index * width)) 22 (width - 3) 18 in
      let chosen = index = state in
      if chosen then Qubix.fill rect theme.main else Qubix.corners rect 4 theme.main;
      Qubix.text (rect.x + ((rect.w - Qubix.text_width name) / 2)) (rect.y + 5) name (if chosen then theme.text_on_main else theme.text))
    states;
  Qubix.text Ui.left 136 result theme.highlight;
  Qubix.title_bar (String.lowercase_ascii title);
  Qubix.hint_bar (hints_for hints) 0 0
