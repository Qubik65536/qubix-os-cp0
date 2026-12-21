(* What the proposed controls share: states along the top that F/X steps through, a line for
   the result of the last action, and the hint bar. The type t is that frame; the functions after
   it read the keys that change a control. *)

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
  (* The last key moved to another state, so a demo can reset what the state starts with. *)
  mutable changed : bool;
}

let make states =
  {
    states = Array.map fst states;
    names = Array.map snd states;
    strip = Qubix.Tabs_state.make ~vertical:true ();
    result = "";
    changed = false;
  }

let state control = control.states.(control.strip.selected)
let disabled control = control.names.(control.strip.selected) = "Disabled"

(* The keys every control shares: Esc leaves, and F/X moves to another state and clears the
   result. None when the key is the control's own. Moving and adjusting repeat while a key is
   held; every other key acts once for each press, so a held Enter checks a box once. *)
let handle_key control (key : Qubix.key) : Demo.reply option =
  control.changed <- false;
  if not key.down then Some Stay
  else if key.repeat && Ui.direction key = None then Some Stay
  else if Qubix.is key Qubix.Key.esc then Some Leave
  else
    match Qubix.Tabs_state.handle_key control.strip key (Array.length control.names) with
    | None -> None
    | Some _ ->
        control.result <- "";
        control.changed <- true;
        Some Stay

(* In the Disabled state, says that the key changes nothing. Returns whether it did. *)
let refused control =
  if disabled control then control.result <- disabled_result;
  disabled control

(* The screen around the control: its own hints, then F/X and Fn+H while they fit. A control
   that fills the width, such as a list or a table, lines up with the states above it; a
   narrower one sits in the middle. *)
let view control ~hints element =
  Qubix.Ui.hints (hints @ [ ("f/x", "state"); ("fn+h", "help") ]);
  let open Qubix.Ui in
  add (tabs ~style:Segmented control.strip control.names);
  add (column () |> grow |> center |> child element);
  add (text control.result |> color Highlight |> padding Small)

(* Z/C, or Fn with them, as -1 or +1. Anything else is 0. *)
let step key = match Ui.direction key with Some Ui.Left -> -1 | Some Ui.Right -> 1 | _ -> 0

(* Whether a key would act on the control: Enter, Z or C. *)
let acts key = Qubix.is key Qubix.Key.enter || step key <> 0

(* An index moved by Z/C within count, wrapping at both ends. *)
let cycle index count key = (index + step key + count) mod count

(* A value moved by Z/C times amount, kept within low and high. *)
let adjust value amount low high key = max low (min high (value + (step key * amount)))
