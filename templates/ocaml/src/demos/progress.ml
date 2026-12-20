(* Progress: how much of a known amount of work is done. *)

let states = [| "Normal"; "Paused"; "Disabled" |]
let state = ref 0
let done_ = ref 60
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
    | None when !state = 1 -> result := "Paused: the value stays"
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        done_ := Control.adjust !done_ 10 0 100 key;
        result := if !done_ = 100 then "Copied" else "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text 20 56 "Copying holiday.mp4" theme.name;
  Qubix.stroke (Qubix.rect 20 74 280 12) 1 theme.main;
  Qubix.fill (Qubix.rect 22 76 (276 * !done_ / 100) 8) (if !state = 0 then theme.highlight else theme.wallpaper);
  Qubix.text 20 96 (Printf.sprintf "%d%%%s" !done_ (if !state = 1 then "  paused" else "")) theme.text;
  Control.frame context ~title:"Progress" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Progress";
        category = Demo.Feedback;
        file = "progress";
        terms = [ "progress bar"; "percent"; "copy" ];
        use_case = "Work of known size, such as copying a file.";
        keys = "C advances, Z goes back. F/X: Normal, Paused and Disabled.";
        result = "Paused keeps the known value instead of resetting it.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
