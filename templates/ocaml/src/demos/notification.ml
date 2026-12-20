(* Notification: a brief banner over what you are doing, without taking the focus. *)

let states = [| "Normal"; "Long text"; "Disabled" |]
let rows = [| "Chat with Ana"; "Chat with Ben"; "Chat with Cai" |]
let state = ref 0
let shown = ref true
let focus = ref 1
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        shown := true;
        result := ""
    | None when !state = 2 && Control.acts key -> result := Control.disabled_result
    | None ->
        (* The list keeps its focus while the banner shows. *)
        focus := Control.cycle !focus (Array.length rows) key;
        if Qubix.is key Qubix.Key.enter then begin
          shown := not !shown;
          result := if !shown then "" else "Dismissed"
        end);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri (fun index row -> Qubix.list_item (Qubix.rect 4 (70 + (index * 22)) 312 22) Qubix.Icon.none row (index = !focus)) rows;
  if !shown then begin
    let banner = Qubix.rect 20 44 280 22 in
    Qubix.fill banner theme.tile;
    Qubix.stroke banner 1 theme.highlight;
    Qubix.text 28 51 (if !state = 1 then "Ben: are you coming to the ..." else "Ben: on my way") theme.name
  end;
  Control.frame context ~title:"Notification" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "dismiss") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Notification";
        category = Demo.Feedback;
        file = "notification";
        terms = [ "banner"; "toast"; "incoming"; "notice" ];
        use_case = "Something arrived, such as a message, while you do something else.";
        keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.";
        result = "The focus stays where it was. Long text is shortened.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
