(* Virtual list: a thousand rows, of which only the visible ones are drawn. *)

let states = [| "Normal"; "Jump 100"; "Disabled" |]
let total = 1000
let rows = 4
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
    | None -> selected := Control.adjust !selected (if !state = 1 then 100 else 1) 0 (total - 1) key);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let first = max 0 (!selected - rows + 1) in
  (* Only these few rows exist on screen; the others are never drawn or stored. *)
  for row = first to first + rows - 1 do
    Qubix.list_item
      (Qubix.rect 4 (44 + ((row - first) * 20)) 312 20)
      Qubix.Icon.none
      (Printf.sprintf "event %04d" (row + 1))
      (row = !selected && !state <> 2)
  done;
  Qubix.text_in Qubix.Small Ui.left 126 (Printf.sprintf "drew %d of %d rows" rows total) theme.text;
  Control.frame context ~title:"Virtual list" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "row") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Virtual list";
        category = Demo.Data;
        file = "virtual_list";
        terms = [ "long list"; "lazy"; "thousand rows"; "performance" ];
        use_case = "A very long list, such as a log, drawn only where it shows.";
        keys = "Z/C moves a row. F/X: Normal, Jump 100 and Disabled.";
        result = "Four rows are drawn at any position, from the first to 1000.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
