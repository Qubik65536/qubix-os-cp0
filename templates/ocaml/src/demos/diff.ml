(* Diff: what changed, with old and new values together. *)

let states = [| "Normal"; "Inline"; "Disabled" |]

(* Each change is a setting with its old and new value. *)
let changes = [| ("timeout", "2 min", "5 min"); ("theme", "default", "orange"); ("sounds", "on", "off") |]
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
    | None -> selected := Control.cycle !selected (Array.length changes) key);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index (name, old, next) ->
      let y = 48 + (index * 24) in
      if index = !selected && !state <> 2 then Qubix.fill (Qubix.rect 4 (y - 4) 312 22) theme.tile;
      Qubix.text 12 y name theme.text;
      if !state = 1 then Qubix.text 100 y (old ^ " -> " ^ next) theme.name
      else begin
        Qubix.text 100 y old theme.wallpaper;
        Qubix.text 210 y next theme.highlight
      end)
    changes;
  Control.frame context ~title:"Diff" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "line") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Diff";
        category = Demo.Data;
        file = "diff";
        terms = [ "changes"; "compare"; "before after"; "review" ];
        use_case = "Review changes before applying them, such as settings.";
        keys = "Z/C selects a change. F/X: Normal, Inline and Disabled.";
        result = "Old and new values stay on the same line in both layouts.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
