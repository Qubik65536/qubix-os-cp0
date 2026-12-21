(* Rating: a few stars that Z and C add or remove. Zero clears it. *)

type state = Normal | Three_stars | Disabled

let control = Control.make [| (Normal, "Normal"); (Three_stars, "Three stars"); (Disabled, "Disabled") |]
let stars = ref 3
let most () = if Control.state control = Three_stars then 3 else 5

(* The guide picked another state. *)
let state_changed () = stars := min !stars (most ())

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        stars := Control.adjust !stars 1 0 (most ()) key;
        control.result <- (if !stars = 0 then "Rating cleared" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  column () |> alignment Center |> gap Medium
  |> children
       [ rating !stars (most ()) ~disabled:(Control.disabled control); text (Printf.sprintf "%d of %d" !stars (most ())) |> color Name ]
  |> Control.view control ~hints:[ ("z/c", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Rating";
      category = Actions;
      kind = Component;
      file = "rating";
      api = [ "ui.rating" ];
      terms = [ "stars"; "favourite"; "score" ];
      use_case = "A quick score, such as for a track.";
      keys = "Z/C removes or adds a star.";
      result = "It stops at zero and at the most stars. Zero clears the rating.";
    }
    ~handle_key view
