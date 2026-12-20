(* Editor: several lines of text with a cursor. Read only lets the cursor move but not change. *)

let states = [| "Normal"; "Read only"; "Disabled" |]
let width = 30

(* Each line is padded with spaces to the full width, so the cursor can go anywhere on it. *)
let text = Array.map (fun line -> Bytes.of_string (line ^ String.make (width - String.length line) ' ')) [| "Buy milk"; "Call Ana"; "Fix bike" |]
let line = ref 0
let column = ref 8
let state = ref 0
let result = ref ""

let move step =
  if step < 0 then begin
    if !column > 0 then decr column
    else if !line > 0 then begin
      decr line;
      column := width - 1
    end
  end
  else if step > 0 then begin
    if !column < width - 1 then incr column
    else if !line < Array.length text - 1 then begin
      incr line;
      column := 0
    end
  end

(* Inserts an a at the cursor and pushes the rest of the line right. *)
let insert () =
  let row = text.(!line) in
  Bytes.blit row !column row (!column + 1) (width - 1 - !column);
  Bytes.set row !column 'a';
  column := min (!column + 1) (width - 1)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        move (Control.step key);
        if Qubix.is key Qubix.Key.enter then
          if !state = 1 then result := "Read only: nothing inserted"
          else begin
            insert ();
            result := "Inserted a"
          end);
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index row ->
      let y = 52 + (index * 18) in
      Qubix.text Ui.left y (Bytes.to_string row) (if !state = 2 then theme.wallpaper else theme.name);
      if index = !line && !state <> 2 then
        Qubix.fill (Qubix.rect (Ui.left + (!column * Qubix.advance Qubix.Mono)) (y - 2) 1 (Qubix.cap_height Qubix.Mono + 4)) theme.highlight)
    text;
  Control.frame context ~title:"Editor" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "cursor"); ("ent", "insert") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Editor";
        category = Demo.Views;
        file = "editor";
        terms = [ "text area"; "multiline"; "cursor"; "notes" ];
        use_case = "Text over several lines, such as a note.";
        keys = "Z/C moves the cursor, Enter inserts an a. F/X: Normal, Read only, Disabled.";
        result = "Read only still moves the cursor but changes nothing.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
