(* Sheet: details that slide over a list, leaving a strip of it visible. *)

let states = [| "Normal"; "Expanded"; "Disabled" |]
let tracks = [| "Night train"; "Harbour lights"; "Slow river" |]
let state = ref 0
let opened = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then
    if not !opened then Leave
    else begin
      opened := false;
      result := "Closed";
      Stay
    end
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        opened := not !opened;
        result := if !opened then "Details open" else "Closed");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri (fun index track -> Qubix.list_item (Qubix.rect 4 (46 + (index * 24)) 312 24) Qubix.Icon.none track (index = 0)) tracks;
  if !opened then begin
    (* Expanded covers more of the list but always leaves its first row. *)
    let top = if !state = 1 then 70 else 94 in
    Qubix.fill (Qubix.rect 4 top 312 (130 - top)) theme.tile;
    Qubix.fill (Qubix.rect 4 top 312 1) theme.highlight;
    Qubix.text 12 (top + 6) "Night train  3:18  FLAC" theme.name;
    if !state = 1 then Qubix.text 12 (top + 24) "Album: Platforms, 2024" theme.text
  end;
  Control.frame context ~title:"Sheet" ~states ~state:!state ~result:!result ~hints:[ ("ent", if !opened then "close" else "details") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Sheet";
        category = Demo.Views;
        file = "sheet";
        terms = [ "bottom sheet"; "details"; "drawer"; "panel" ];
        use_case = "Details of one item without leaving the list, such as a track.";
        keys = "Enter opens or closes; Esc closes. F/X: Normal, Expanded and Disabled.";
        result = "A strip of the list always stays visible above it.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
