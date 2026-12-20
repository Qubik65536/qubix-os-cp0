(* Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats. *)

let states = [| "Normal"; "Toggle"; "Busy"; "Disabled" |]
let state = ref 0
let saves = ref 0
let pinned = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None -> (
        match !state with
        | 0 ->
            incr saves;
            result := Printf.sprintf "Saved %d time%s" !saves (if !saves = 1 then "" else "s")
        | 1 ->
            pinned := not !pinned;
            result := if !pinned then "Pinned" else "Unpinned"
        | 2 -> result := "Busy: Enter ignored, one save runs"
        | _ -> result := Control.disabled_result));
    Stay
  end

let render (context : Qubix.context) =
  let label = match !state with 1 -> "Pin track" | 2 -> "Saving..." | _ -> "Save draft" in
  Control.box context.theme 70 168 label ~filled:(!state <> 1 || !pinned) ~muted:(!state >= 2);
  Control.frame context ~title:"Button" ~states ~state:!state ~result:!result ~hints:[ ("ent", "act") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Button";
        category = Demo.Actions;
        file = "button";
        terms = [ "Toggle"; "pressed"; "busy"; "action" ];
        use_case = "One action, such as Save. A toggle keeps its pressed state.";
        keys = "Enter acts. F/X: Normal, Toggle, Busy and Disabled.";
        result = "Busy ignores a second Enter, so only one save runs.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
