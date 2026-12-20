(* Message: a conversation of bubbles, one selected at a time. *)

let states = [| "Normal"; "Attachment"; "Disabled" |]

(* Each line says whether it is mine, and its text. *)
let lines = [| (false, "Are you at the park?"); (true, "Yes, by the lake"); (false, "Coming now") |]
let state = ref 0
let selected = ref 1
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
    | None -> selected := Control.cycle !selected (Array.length lines) key);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index (mine, line) ->
      let text = if !state = 1 && index = 1 then "[photo.jpg 12 KB]" else line in
      let width = Qubix.text_width text + 12 in
      let rect = Qubix.rect (if mine then 316 - width - 4 else 8) (46 + (index * 26)) width 22 in
      Qubix.fill rect (if mine then theme.main else theme.tile);
      if index = !selected && !state <> 2 then Qubix.stroke rect 1 theme.highlight;
      Qubix.text (rect.x + 6) (rect.y + 6) text (if mine then theme.text_on_main else theme.name))
    lines;
  Control.frame context ~title:"Message" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "select") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Message";
        category = Demo.Feedback;
        file = "message";
        terms = [ "chat"; "bubble"; "conversation"; "lora" ];
        use_case = "A conversation, such as LoRa Messages.";
        keys = "Z/C selects a message. F/X: Normal, Attachment and Disabled.";
        result = "Yours sit on the right. The selection shows in context.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
