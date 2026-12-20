(* Badge: a small count on something, such as unread messages. *)

let states = [| "Normal"; "Compact"; "Disabled" |]
let state = ref 0
let count = ref 98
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
    | None ->
        count := Control.adjust !count 1 0 120 key;
        result := if !count > 99 then "Shown as 99+" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.tile (Qubix.rect 109 50 102 62) Qubix.Icon.messages "messages" false;
  if !count > 0 then begin
    let compact = !state = 1 in
    let text = if compact then "" else if !count > 99 then "99+" else string_of_int !count in
    let width = if compact then 8 else Qubix.text_width text + 8 in
    Qubix.fill (Qubix.rect (205 - width) 46 width (if compact then 8 else 15)) (if !state = 2 then theme.wallpaper else theme.highlight);
    Qubix.text (209 - width) 49 text theme.background
  end;
  Control.frame context ~title:"Badge" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Badge";
        category = Demo.Feedback;
        file = "badge";
        terms = [ "count"; "unread"; "dot" ];
        use_case = "A count that waits for you, such as unread messages.";
        keys = "Z/C changes the count. F/X: Normal, Compact and Disabled.";
        result = "Above 99 it shows 99+. At zero it disappears.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
