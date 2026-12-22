(* Message: a conversation of bubbles, one selected at a time. *)

type state = Normal | Attachment | Disabled

let control = Control.make [| (Normal, "Normal"); (Attachment, "Attachment"); (Disabled, "Disabled") |]

(* Who wrote each line: true for yours. *)
let lines = [| (false, "Are you at the park?"); (true, "Yes, by the lake"); (false, "Coming now") |]

let selected = { (Qubix.Tabs_state.make ~vertical:true ()) with selected = 1 }

(* A message: yours on the right in the main colour, the others on the left. *)
let bubble label ~mine ~chosen =
  let open Qubix.Ui in
  let box =
    row () |> height compact_height |> alignment Center |> padding_x Medium
    |> background (if mine then Main else Tile)
    |> color (if mine then Text_on_main else Name)
    |> child (text label)
  in
  if chosen then ignore (border Highlight box);
  row () |> justify (if mine then End else Start) |> child box

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.row_step key <> 0 && not (Control.refused control) then
        ignore (Qubix.Tabs_state.handle_key selected key (Array.length lines));
      Stay

let view () =
  let open Qubix.Ui in
  let shown index (mine, line) =
    let attachment = Control.state control = Attachment && index = 1 in
    bubble (if attachment then "[photo.jpg 12 KB]" else line) ~mine ~chosen:(index = selected.selected)
  in
  column () |> fill_width |> gap Small |> disabled (Control.disabled control)
  |> children (Array.to_list (Array.mapi shown lines))
  |> Control.view control ~hints:[ ("F/X", "Select") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Message";
      category = Feedback;
      kind = Recipe;
      file = "message";
      api = [ "TabsState" ];
      terms = [ "chat"; "bubble"; "conversation"; "lora" ];
      use_case = "Show a conversation, as in LoRa Messages.";
      keys = "F/X selects a message.";
      result = "Yours sit on the right. The selection shows in context.";
    }
    ~handle_key view
