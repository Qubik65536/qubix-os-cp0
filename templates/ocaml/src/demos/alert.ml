(* Alert: a notice that stays until dismissed, and says what to do next. *)

type state = Normal | Error | Disabled

let control = Control.make [| (Normal, "Normal"); (Error, "Error"); (Disabled, "Disabled") |]
let shown = ref true

(* The guide picked another state. *)
let state_changed () = shown := true

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then begin
        shown := not !shown;
        control.result <- (if !shown then "" else "It's dismissed. Enter shows it again.")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let failed = Control.state control = Error in
  let notice =
    if not !shown then box ()
    else
      alert ~failed
        (if failed then "Could Not Save" else "Storage Almost Full")
        (if failed then "Free 2 MB, then press Enter to retry." else "12 MB are left. Old recordings use most.")
      |> fill_width
      |> disabled (Control.disabled control)
      |> child (text "Enter dismisses it.")
  in
  Control.view control ~hints:[ ("Ent", "Dismiss") ] notice

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Alert";
      category = Feedback;
      kind = Component;
      file = "alert";
      api = [ "ui.alert" ];
      terms = [ "warning"; "error"; "notice" ];
      use_case = "Something needs attention, such as a failed save.";
      keys = "Enter dismisses or shows it.";
      result = "The error says what to do to retry, not only what failed.";
    }
    ~handle_key view
