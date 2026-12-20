(* Accordion: a section that opens for details and closes to a summary. *)

let states = [| "Normal"; "Details"; "Disabled" |]
let state = ref 0
let opened = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        opened := next = 1;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        opened := not !opened;
        result := if !opened then "Expanded" else "Collapsed");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.list_item (Qubix.rect 4 46 312 24) Qubix.Icon.none (if !opened then "v Audio" else "> Audio") (!state <> 2);
  if !opened then begin
    (* Below the header, which ends at row 1. *)
    Ui.readout theme 2 "  Volume" "70%";
    Ui.readout theme 3 "  Key sounds" "on"
  end
  else Qubix.text 20 78 "Volume 70%, key sounds on" theme.text;
  Control.frame context ~title:"Accordion" ~states ~state:!state ~result:!result ~hints:[ ("ent", "expand") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Accordion";
        category = Demo.Navigation;
        file = "accordion";
        terms = [ "expand"; "collapse"; "section"; "show more" ];
        use_case = "Details that most people skip, such as extra audio settings.";
        keys = "Enter opens or closes. F/X: Normal, Details and Disabled.";
        result = "Closed, a summary line still shows the values.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
