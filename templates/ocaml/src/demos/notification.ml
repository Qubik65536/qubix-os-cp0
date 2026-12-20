(* Notification: a brief banner over what you are doing, without taking the focus. *)

type state = Normal | Long_text | Disabled

let control = Control.make [| (Normal, "Normal"); (Long_text, "Long text"); (Disabled, "Disabled") |]
let chats = [| "Chat with Ana"; "Chat with Ben"; "Chat with Cai" |]
let focus = { (Qubix.Tabs_state.make ()) with selected = 1 }
let shown = ref true

let handle_key key : Demo.reply =
  match Control.handle_key control key with
  | Some reply ->
      if control.changed then shown := true;
      reply
  | None ->
      if Control.acts key && not (Control.refused control) then begin
        (* The list keeps its focus while the banner shows. *)
        ignore (Qubix.Tabs_state.handle_key focus key (Array.length chats));
        if Qubix.is key Qubix.Key.enter then begin
          shown := not !shown;
          control.result <- (if !shown then "" else "Dismissed")
        end
      end;
      Stay

let view () =
  let open Qubix.Ui in
  (* The kit shortens a message that is too long for the banner. *)
  if !shown then
    notification (if Control.state control = Long_text then "Ben: are you coming to the party tonight?" else "Ben: on my way");
  menu focus chats |> fill_width |> disabled (Control.disabled control) |> Control.view control ~hints:[ ("z/c", "move"); ("ent", "dismiss") ]

let demo =
  Demo.of_view
    {
      name = "Notification";
      category = Feedback;
      file = "notification";
      terms = [ "banner"; "toast"; "incoming"; "notice" ];
      use_case = "Something arrived, such as a message, while you do something else.";
      keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.";
      result = "The focus stays where it was. Long text is shortened.";
    }
    ~handle_key view
