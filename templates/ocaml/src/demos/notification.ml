(* Notification: a brief banner over what you are doing, without taking the focus. *)

type state = Normal | Long_text | Disabled

let control = Control.make [| (Normal, "Normal"); (Long_text, "Long text"); (Disabled, "Disabled") |]
let chats = [| "Chat with Ana"; "Chat with Ben"; "Chat with Cai" |]
let focus = { (Qubix.Tabs_state.make ~vertical:true ()) with selected = 1 }
let shown = ref true

(* The guide picked another state. *)
let state_changed () = shown := true

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts_on_rows key && not (Control.refused control) then begin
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
  (* The banner takes the top of the content, so the states go to the bottom. *)
  menu focus chats |> fill_width |> disabled (Control.disabled control)
  |> Control.view_states_below control ~hints:[ ("f/x", "move"); ("ent", "dismiss") ]

let demo =
  Demo.of_view ~states:(Control.states control ~state_changed)
    {
      name = "Notification";
      category = Feedback;
      kind = Component;
      file = "notification";
      api = [ "ui.notification"; "ui.menu" ];
      terms = [ "banner"; "toast"; "incoming"; "notice" ];
      use_case = "Something arrived, such as a message, while you do something else.";
      keys = "F/X still moves the list. Enter dismisses.";
      result = "The focus stays. Long text is cut.";
    }
    ~handle_key view
