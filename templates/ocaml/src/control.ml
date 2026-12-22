(* What the components share: states along the top, which the guide picks, a line for the
   result of the last action, and the hint bar. The type t is that frame; the functions after it
   read the keys that change a control. The demo keeps every key but Esc, so F/X can move through
   a menu and letters can type into a field. *)

(* What a key does in the Disabled state, which every control has. *)
let disabled_result = "It's disabled, so nothing changes."

(* The frame of a control demo: its states along the top, the control in the middle, the result
   of the last key under it, and the hints. Each state comes with its name; the one named
   Disabled refuses every key. The guide picks the state (see states). *)
type 'state t = {
  states : 'state array;
  names : string array;
  strip : Qubix.Tabs_state.t;
  (* What the last key did, or why it did nothing. *)
  mutable result : string;
}

let make states =
  {
    states = Array.map fst states;
    names = Array.map snd states;
    strip = Qubix.Tabs_state.make ();
    result = "";
  }

let state control = control.states.(control.strip.selected)
let index control = control.strip.selected
let disabled control = control.names.(control.strip.selected) = "Disabled"

(* Moves to another state, as the guide does, and clears the result. *)
let select control index =
  control.strip.selected <- min index (Array.length control.names - 1);
  control.result <- ""

(* The states for the catalogue's guide, which picks them. After a pick, state_changed sets what
   the new state starts with. *)
let states ?(state_changed = ignore) control : Demo.states =
  {
    names = control.names;
    current = (fun () -> index control);
    pick =
      (fun index ->
        select control index;
        state_changed ());
  }

(* The keys every control shares: Esc leaves. None when the key is the control's own. Moving and
   adjusting repeat while a key is held; every other key acts once for each press, so a held
   Enter checks a box once. *)
let handle_key (key : Qubix.key) : Demo.reply option =
  if not key.down then Some Stay
  else if key.repeat && Ui.direction key = None then Some Stay
  else if Qubix.is key Qubix.Key.esc then Some Leave
  else None

(* In the Disabled state, says that the key changes nothing. Returns whether it did. *)
let refused control =
  if disabled control then control.result <- disabled_result;
  disabled control

(* The control's own hints, then Fn+H while it fits, and the parts of the screen: the states
   above the control, or at the bottom under a room kept clear at the top. *)
let frame control ~hints ~states_below element =
  Qubix.Ui.hints (hints @ [ ("Fn+H", "State") ]);
  let open Qubix.Ui in
  let strip = tabs ~style:Segmented control.strip control.names in
  let body = column () |> grow |> center |> child element in
  let result = text control.result |> color Highlight |> padding Small in
  if states_below then List.iter add [ column () |> height compact_height; body; result; strip ] else List.iter add [ strip; body; result ]

(* The screen around the control: its own hints, then Fn+H while it fits. A control that fills
   the width, such as a list or a table, lines up with the states above it; a narrower one sits
   in the middle. *)
let view control ~hints element = frame control ~hints ~states_below:false element

(* The same screen for a control whose layer covers the top of the content, as a notification
   does: the layer's room stays clear, and the states go to the bottom. *)
let view_states_below control ~hints element = frame control ~hints ~states_below:true element

(* Z/C, or Fn with them, as -1 or +1. Anything else is 0. *)
let step key = match Ui.direction key with Some Ui.Left -> -1 | Some Ui.Right -> 1 | _ -> 0

(* F/X, or Fn with them, as -1 or +1: a move up or down a column of choices. Anything else is
   0. *)
let row_step key = match Ui.direction key with Some Ui.Up -> -1 | Some Ui.Down -> 1 | _ -> 0

(* Whether a key would act on the control: Enter, Z or C. *)
let acts key = Qubix.is key Qubix.Key.enter || step key <> 0

(* Whether a key would act on a column of choices: Enter, F or X. *)
let acts_on_rows key = Qubix.is key Qubix.Key.enter || row_step key <> 0

(* An index moved by one within count, wrapping at both ends. *)
let wrapped index count by = (index + by + count) mod count

(* An index moved by Z/C within count, wrapping at both ends. *)
let cycle index count key = wrapped index count (step key)

(* An index moved by F/X within count, wrapping at both ends, for rows down the screen. *)
let cycle_rows index count key = wrapped index count (row_step key)

(* A value moved by Z/C times amount, kept within low and high. *)
let adjust value amount low high key = max low (min high (value + (step key * amount)))
