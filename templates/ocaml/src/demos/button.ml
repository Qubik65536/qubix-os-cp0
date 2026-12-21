(* Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats. *)

type state = Normal | Toggle | Busy | Disabled

let control = Control.make [| (Normal, "Normal"); (Toggle, "Toggle"); (Busy, "Busy"); (Disabled, "Disabled") |]
let saves = ref 0
let pinned = ref false

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        match Control.state control with
        | Normal ->
            incr saves;
            control.result <- Printf.sprintf "Saved %d time%s" !saves (if !saves = 1 then "" else "s")
        | Toggle ->
            pinned := not !pinned;
            control.result <- (if !pinned then "Pinned" else "Unpinned")
        | Busy -> control.result <- "Busy: Enter ignored, one save runs"
        | Disabled -> ()
      end;
      Stay

let view () =
  let state = Control.state control in
  let label = match state with Toggle -> "Pin track" | Busy -> "Saving..." | Normal | Disabled -> "Save draft" in
  (* A toggle is filled while it is pressed. *)
  Qubix.Ui.button label ~primary:(state <> Toggle || !pinned) ~disabled:(state = Busy || state = Disabled)
  |> Control.view control ~hints:[ ("ent", "act") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Button";
      category = Actions;
      kind = Component;
      file = "button";
      api = [ "ui.button" ];
      terms = [ "Toggle"; "pressed"; "busy"; "action" ];
      use_case = "One action, such as Save. A toggle keeps its pressed state.";
      keys = "Enter acts.";
      result = "Busy ignores a second Enter, so only one save runs.";
    }
    ~handle_key view
