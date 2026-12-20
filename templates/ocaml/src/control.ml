(* What the proposed controls share: states along the top that F/X steps through, a line for
   the result of the last action, and the hint bar. The type t is the frame for demos that have a
   view; the functions after it are for those that draw by hand. *)

(* What a key does in the Disabled state, which every control has. *)
let disabled_result = "Disabled: no change"

(* The frame of a control demo: its states along the top, the control in the middle, the result
   of the last key under it, and the hints. Each state comes with its name; the one named
   Disabled refuses every key. *)
type 'state t = {
  states : 'state array;
  names : string array;
  strip : Qubix.Tabs_state.t;
  (* What the last key did, or why it did nothing. *)
  mutable result : string;
}

let make states =
  { states = Array.map fst states; names = Array.map snd states; strip = Qubix.Tabs_state.make ~vertical:true (); result = "" }

let state control = control.states.(control.strip.selected)
let disabled control = control.names.(control.strip.selected) = "Disabled"

(* The keys every control shares: Esc leaves, and F/X moves to another state and clears the
   result. None when the key is the control's own. *)
let handle_key control (key : Qubix.key) : Demo.reply option =
  if not key.down then Some Stay
  else if Qubix.is key Qubix.Key.esc then Some Leave
  else
    match Qubix.Tabs_state.handle_key control.strip key (Array.length control.names) with
    | None -> None
    | Some _ ->
        control.result <- "";
        Some Stay

(* In the Disabled state, says that the key changes nothing. Returns whether it did. *)
let refused control =
  if disabled control then control.result <- disabled_result;
  disabled control

(* The screen around the control: its own hints, then F/X and Fn+H while they fit. *)
let view control ~hints element =
  Qubix.Ui.hints (hints @ [ ("f/x", "state"); ("fn+h", "help") ]);
  let open Qubix.Ui in
  add (tabs ~style:Segmented control.strip control.names);
  add (column () |> grow |> center |> padding_sides ~left:Large ~right:Large |> child element);
  add (text control.result |> color Highlight |> padding Small)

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
