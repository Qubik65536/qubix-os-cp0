(* Rating: a few stars that Z and C add or remove. Zero clears it. *)

let states = [| "Normal"; "Three stars"; "Disabled" |]
let state = ref 0
let stars = ref 3
let result = ref ""
let maximum () = if !state = 1 then 3 else 5

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        stars := min !stars (maximum ());
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        stars := Control.adjust !stars 1 0 (maximum ()) key;
        result := if !stars = 0 then "Rating cleared" else "");
    Stay
  end

let star x color = Qubix.polygon [| x; 66.0; x +. 9.0; 76.0; x; 86.0; x -. 9.0; 76.0 |] color

let render (context : Qubix.context) =
  let theme = context.theme in
  let count = maximum () in
  for index = 0 to count - 1 do
    let x = 160.0 +. ((float_of_int index -. (float_of_int (count - 1) /. 2.0)) *. 26.0) in
    star x (if index < !stars && !state <> 2 then theme.highlight else theme.tile)
  done;
  Qubix.text 128 96 (Printf.sprintf "%d of %d" !stars count) theme.name;
  Control.frame context ~title:"Rating" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "-/+") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Rating";
        category = Demo.Actions;
        file = "rating";
        terms = [ "stars"; "favourite"; "score" ];
        use_case = "A quick score, such as for a track.";
        keys = "Z/C removes or adds a star. F/X: Normal, Three stars and Disabled.";
        result = "It stops at zero and at the most stars. Zero clears the rating.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
