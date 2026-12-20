(* Clipboard: copies the selection. An empty selection copies nothing. *)

let states = [| "Normal"; "No text"; "Disabled" |]
let sample = "Hello Qubix"
let state = ref 0
let copied = ref 0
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
            copied := String.length sample;
            result := Printf.sprintf "Copied %d characters" !copied
        | 1 -> result := "Nothing selected: nothing copied"
        | _ -> result := Control.disabled_result));
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  let advance = Qubix.advance Qubix.Mono in
  Qubix.text 30 70 ("Say " ^ sample ^ " to your friends") theme.text;
  (* The selection: the sample, highlighted, unless the state has none. *)
  if !state <> 1 then begin
    Qubix.fill (Qubix.rect (30 + (4 * advance) - 1) 66 (Qubix.text_width sample + 2) 17) theme.main;
    Qubix.text (30 + (4 * advance)) 70 sample theme.text_on_main
  end;
  Qubix.text 30 96 ("clipboard: " ^ (if !copied > 0 then sample else "empty")) theme.name;
  Control.frame context ~title:"Clipboard" ~states ~state:!state ~result:!result ~hints:[ ("ent", "copy") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Clipboard";
        category = Demo.Actions;
        file = "clipboard";
        terms = [ "copy"; "paste"; "selection" ];
        use_case = "Copy what is selected, for pasting elsewhere.";
        keys = "Enter copies. F/X: Normal, No text and Disabled.";
        result = "With nothing selected, the clipboard keeps what it had.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
