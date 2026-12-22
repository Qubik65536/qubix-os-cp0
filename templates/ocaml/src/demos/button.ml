(* Button: an action on Enter that takes a while, and a toggle that stays pressed. *)

type state = Normal | Toggle | Disabled

let control = Control.make [| (Normal, "Normal"); (Toggle, "Toggle"); (Disabled, "Disabled") |]

(* How long a save takes, in milliseconds, and how often the spinner moves meanwhile. *)
let save_ms = 1500
let tick_ms = 100

(* Saves started since the demo opened: a second Enter during a save starts none. *)
let started = ref 0

(* Milliseconds into the save that runs, or none when none does. *)
let saving = ref None

let pinned = ref false

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Qubix.is key Qubix.Key.enter && not (Control.refused control) then
        if Control.state control = Toggle then begin
          pinned := not !pinned;
          control.result <- (if !pinned then "Pinned" else "Unpinned")
        end
        else if !saving <> None then control.result <- "Busy: Enter Ignored"
        else begin
          saving := Some 0;
          incr started;
          control.result <- Printf.sprintf "Save %d Started" !started
        end;
      Stay

(* Only a save that runs asks for time. *)
let tick_interval () = if !saving <> None then Some tick_ms else None

let tick elapsed_ms =
  match !saving with
  | None -> ()
  | Some so_far when so_far + elapsed_ms < save_ms -> saving := Some (so_far + elapsed_ms)
  | Some _ ->
      saving := None;
      control.result <- Printf.sprintf "Saved: %d Started" !started

let view () =
  let open Qubix.Ui in
  if Control.state control = Toggle then
    (* Pressed shows in the label and the line under it, apart from the button's emphasis. *)
    column () |> gap Medium |> alignment Center
    |> children [ button (if !pinned then "Pinned" else "Pin Track"); text (if !pinned then "Pressed" else "Not Pressed") |> color Name ]
    |> Control.view control ~hints:[ ("Ent", if !pinned then "Unpin" else "Pin") ]
  else
    let running = !saving <> None in
    (* Kept in single precision, as the kit's angles are. *)
    let angle = Ui.single (Ui.single (float_of_int (Option.value !saving ~default:0) /. 1000.0) *. 6.0) in
    let shown = button (if running then "Saving..." else "Save Draft") ~primary:true ~disabled:(running || Control.disabled control) in
    row () |> gap Medium |> alignment Center
    |> children (if running then [ shown; spinner angle ~running:true ] else [ shown ])
    |> Control.view control ~hints:(if running then [] else [ ("Ent", "Save") ])

let demo =
  Demo.of_view ~tick_interval ~tick ~states:(Control.states control)
    {
      name = "Button";
      category = Actions;
      kind = Component;
      file = "button";
      api = [ "ui.button"; "ui.spinner"; "tickInterval" ];
      terms = [ "Toggle"; "pressed"; "busy"; "action" ];
      use_case = "Start an action like Save, or toggle.";
      keys = "Enter saves; press it again while it saves.";
      result = "One save runs at a time, and the count says how many started.";
    }
    ~handle_key view
