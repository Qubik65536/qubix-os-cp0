(* Rating: a few stars that Z and C add or remove. Zero clears it. *)

type state = Normal | Three_stars | Disabled

let control = Control.make [| (Normal, "Normal"); (Three_stars, "Three Stars"); (Disabled, "Disabled") |]
(* The kit's state counts the stars, stays within zero and the most, and gives the hint. *)
let stars = ref { (Qubix.Range.make ~max:5 3) with keys = Qubix.Bindings.group Qubix.Range.default_keys Less More "-/+" }

(* The guide picked another state. *)
let state_changed () =
  let max = if Control.state control = Three_stars then 3 else 5 in
  stars := { !stars with max; value = min !stars.value max; disabled = Control.disabled control }

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let next, outcome = Qubix.Range.update !stars key in
      stars := next;
      (match outcome with
      | Qubix.Ignored -> ()
      | Used when next.disabled -> control.result <- Control.disabled_result
      | Used | Changed -> control.result <- (if next.value = 0 then "Rating Cleared" else ""));
      Stay

let view () =
  let open Qubix.Ui in
  let { Qubix.Range.value; max; disabled = off; _ } = !stars in
  Qubix.Hint.add (Qubix.Range.hints !stars);
  column () |> alignment Center |> gap Medium
  |> children [ rating value max ~disabled:off; text (Printf.sprintf "%d of %d" value max) |> color Name ]
  |> Control.view control ~hints:[]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Rating";
      category = Actions;
      kind = Component;
      file = "rating";
      api = [ "ui.rating"; "StepperState" ];
      terms = [ "stars"; "favourite"; "score" ];
      use_case = "Give a quick score, such as for a track.";
      keys = "Z/C removes or adds a star.";
      result = "It stops at zero and at the most stars. Zero clears the rating.";
    }
    ~handle_key view
