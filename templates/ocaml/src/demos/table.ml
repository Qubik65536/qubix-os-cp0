(* Table: rows and aligned columns, sortable without losing alignment. *)

let states = [| "Normal"; "By peak"; "Disabled" |]

(* Each row is a track with its peak and average level. *)
let by_name = [| ("Bass", -8, -18); ("Drum", -4, -12); ("Lead", -6, -15) |]
let by_peak = [| by_name.(1); by_name.(2); by_name.(0) |]
let state = ref 0
let selected = ref 0
let result = ref ""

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
    | None -> selected := Control.cycle !selected (Array.length by_name) key);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text 12 48 "Track" theme.text;
  Qubix.text_right 210 48 "Peak" theme.text;
  Qubix.text_right 300 48 "Average" theme.text;
  Array.iteri
    (fun index (track, peak, average) ->
      let rect = Qubix.rect 4 (62 + (index * 20)) 312 20 in
      let chosen = index = !selected && !state <> 2 in
      Qubix.list_item rect Qubix.Icon.none track chosen;
      let color = if chosen && theme.selected_fill then theme.text_on_main else theme.name in
      Qubix.text_right 210 (rect.y + 6) (string_of_int peak) color;
      Qubix.text_right 300 (rect.y + 6) (string_of_int average) color)
    (if !state = 1 then by_peak else by_name);
  Control.frame context ~title:"Table" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "row") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Table";
        category = Demo.Data;
        file = "table";
        terms = [ "columns"; "grid"; "sort"; "levels" ];
        use_case = "Rows with several values each, such as track levels.";
        keys = "Z/C selects a row. F/X: Normal, By peak and Disabled.";
        result = "Numbers align on the right in both orders.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
