(* Badge: a small count on something, such as unread messages. *)

type state = Normal | Compact | Disabled

let control = Control.make [| (Normal, "Normal"); (Compact, "Compact"); (Disabled, "Disabled") |]
let count = ref 98

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        count := Control.adjust !count 1 0 120 key;
        control.result <- (if !count > 99 then "It shows 99+." else "")
      end;
      Stay

let view () =
  let open Qubix.Ui in
  tile Qubix.Icon.messages "Messages"
  |> child (badge !count ~dot:(Control.state control = Compact) ~disabled:(Control.disabled control) |> at Top_right Small Small)
  |> Control.view control ~hints:[ ("Z/C", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Badge";
      category = Feedback;
      kind = Component;
      file = "badge";
      api = [ "ui.badge"; "ui.tile" ];
      terms = [ "count"; "unread"; "dot" ];
      use_case = "Show a count that waits for you, such as unread messages.";
      keys = "Z/C changes the count.";
      result = "Above 99 it shows 99+. At zero it disappears.";
    }
    ~handle_key view
