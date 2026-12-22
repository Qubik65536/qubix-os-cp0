(* Slider: a value between two ends. Z and C step it, Fine steps by one. *)

type state = Normal | Fine | Disabled

let control = Control.make [| (Normal, "Normal"); (Fine, "Fine"); (Disabled, "Disabled") |]
(* The kit's state steps it, stays at the ends and gives the hint. *)
let volume = ref { (Qubix.Range.make ~step:10 70) with keys = Qubix.Bindings.group Qubix.Range.default_keys Less More "-/+" }

(* The guide picked another state. *)
let state_changed () = volume := { !volume with step = (if Control.state control = Fine then 1 else 10); disabled = Control.disabled control }

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      let next, outcome = Qubix.Range.update !volume key in
      volume := next;
      (match outcome with
      | Qubix.Ignored -> ()
      | Used -> control.result <- (if next.disabled then Control.disabled_result else "At the End")
      | Changed -> control.result <- (if next.value = next.min || next.value = next.max then "At the End" else ""));
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  Qubix.Hint.add (Qubix.Range.hints !volume);
  column () |> fill_width |> gap Medium |> disabled off
  |> children
       [
         text "Volume" |> color Name;
         row () |> gap Medium |> alignment Center
         |> children
              [
                slider !volume.value ~disabled:off;
                (* As wide as the widest value, so the track keeps its length. *)
                text (Printf.sprintf "%d%%" !volume.value) |> width (Qubix.text_width "100%") |> color Name;
              ];
       ]
  |> Control.view control ~hints:[]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Slider";
      category = Fields;
      kind = Component;
      file = "slider";
      api = [ "ui.slider"; "SliderState" ];
      terms = [ "range"; "volume"; "value" ];
      use_case = "Set a value between two ends, such as volume.";
      keys = "C raises it from 70% to 80%.";
      result = "The same key adds one point in Fine and nothing in Disabled.";
    }
    ~handle_key view
