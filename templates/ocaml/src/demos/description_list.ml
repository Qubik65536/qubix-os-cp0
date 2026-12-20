(* Description list: labels and values aligned, with long values shortened. *)

let states = [| "Normal"; "Long value"; "Disabled" |]
let labels = [| "Title"; "Album"; "Length" |]
let state = ref 0
let selected = ref 0
let result = ref ""

let value = function
  | 0 -> if !state = 1 then "A very long title that does not fit on this line" else "Night train"
  | 1 -> "Platforms"
  | _ -> "3:18"

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        selected := Control.cycle !selected (Array.length labels) key;
        let text = value !selected in
        result := if String.length text > 24 then String.sub text 0 24 else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index label ->
      let y = 50 + (index * 22) in
      let chosen = index = !selected && !state <> 2 in
      Qubix.text 12 y label (if chosen then theme.highlight else theme.text);
      let text = value index in
      (* Labels keep their column. A value that does not fit ends in an ellipsis. *)
      let shown = if String.length text > 24 then String.sub text 0 21 ^ "..." else text in
      Qubix.text 100 y shown theme.name)
    labels;
  Control.frame context ~title:"Description list" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "select") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Description list";
        category = Demo.Data;
        file = "description_list";
        terms = [ "properties"; "details"; "key value"; "info" ];
        use_case = "Named properties of one thing, such as a track.";
        keys = "Z/C selects a property. F/X: Normal, Long value and Disabled.";
        result = "Long values end in ... and the labels stay aligned.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
