(* Editor: several lines of text with a cursor. Read only lets the cursor move but not change. *)

type state = Normal | Read_only | Disabled

let control = Control.make [| (Normal, "Normal"); (Read_only, "Read Only"); (Disabled, "Disabled") |]
let width = 30

(* A line of the editor: the text, padded with spaces to the width. *)
let padded line = Bytes.of_string (line ^ String.make (width - String.length line) ' ')

let lines = [| padded "Buy milk"; padded "Call Ana"; padded "Fix bike" |]
let cursor_line = ref 0
let cursor_column = ref 8

let move_left () =
  if !cursor_column > 0 then decr cursor_column
  else if !cursor_line > 0 then begin
    decr cursor_line;
    cursor_column := width - 1
  end

let move_right () =
  if !cursor_column < width - 1 then incr cursor_column
  else if !cursor_line < Array.length lines - 1 then begin
    incr cursor_line;
    cursor_column := 0
  end

(* Inserts an a at the cursor and pushes the rest of the line right. *)
let insert () =
  let row = lines.(!cursor_line) in
  Bytes.blit row !cursor_column row (!cursor_column + 1) (width - 1 - !cursor_column);
  Bytes.set row !cursor_column 'a';
  cursor_column := min (!cursor_column + 1) (width - 1)

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.acts key && not (Control.refused control) then begin
        (match Control.step key with -1 -> move_left () | 1 -> move_right () | _ -> ());
        if Qubix.is key Qubix.Key.enter then
          if Control.state control = Read_only then control.result <- "It's read only: nothing is inserted."
          else begin
            insert ();
            control.result <- "An a is inserted."
          end
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let off = Control.disabled control in
  let shown index row =
    let line_text = text (Bytes.to_string row) |> color Name in
    (* The cursor is a line one character wide in front of its column. *)
    if index = !cursor_line && not off then
      line_text
      |> child
           (box () |> size 1 (Qubix.line_height Mono) |> background Highlight |> at Top_left (Px (!cursor_column * Qubix.advance Mono)) (Px 0))
    else line_text
  in
  column () |> gap Small |> disabled off
  |> children (Array.to_list (Array.mapi shown lines))
  |> Control.view control ~hints:[ ("Z/C", "Cursor"); ("Ent", "Insert") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Editor";
      category = Views;
      kind = Simulation;
      file = "editor";
      api = [];
      terms = [ "text area"; "multiline"; "cursor"; "notes" ];
      use_case = "Edit several lines of text, as notes.";
      keys = "Z/C moves the cursor, Enter inserts an a.";
      result = "It pretends: Enter puts an a. Read only changes nothing.";
    }
    ~handle_key view
