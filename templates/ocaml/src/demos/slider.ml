(* Slider: a value between two ends. Z and C step it, Fine steps by one. *)

type state = Normal | Fine | Disabled

let control = Control.make [| (Normal, "Normal"); (Fine, "Fine"); (Disabled, "Disabled") |]
let value = ref 70

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        value := Control.adjust !value (if Control.state control = Fine then 1 else 10) 0 100 key;
        control.result <- (if !value = 0 || !value = 100 then "At the end" else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  column () |> fill_width |> gap Medium |> disabled off
  |> children
       [
         text "Volume" |> color Name;
         row () |> gap Medium |> alignment Center
         |> children
              [
                slider !value ~disabled:off;
                (* As wide as the widest value, so the track keeps its length. *)
                text (Printf.sprintf "%d%%" !value) |> width (Qubix.text_width "100%") |> color Name;
              ];
       ]
  |> Control.view control ~hints:[ ("z/c", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Slider";
      category = Fields;
      kind = Component;
      file = "slider";
      api = [ "ui.slider" ];
      terms = [ "range"; "volume"; "value" ];
      use_case = "A value between two ends, such as volume.";
      keys = "C raises it from 70% to 80%.";
      result = "The same key adds one point in Fine and nothing in Disabled.";
    }
    ~handle_key view
