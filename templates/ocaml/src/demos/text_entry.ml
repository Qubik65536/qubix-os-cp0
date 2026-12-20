(* Text entry: a field where plain letters type, with Backspace and a line to commit. *)

let limit = 30
let line = Qubix.field_open limit false

(* The committed lines, newest first. *)
let committed = ref []

let commit () =
  let text = Qubix.field_text line in
  if text <> "" then begin
    committed := List.filteri (fun index _ -> index < 3) (text :: !committed);
    Qubix.field_set_text line ""
  end

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then commit ()
    else if key.ctrl && Qubix.character key = Some 'u' then Qubix.field_set_text line ""
    else if (Qubix.character key <> None && (not key.ctrl) && not key.alt) || Qubix.is key Qubix.Key.space || Qubix.is key Qubix.Key.backspace
    then
      (* The field takes characters, Space and Backspace, and nothing else. *)
      ignore (Qubix.field_key line key);
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("ent", "commit"); ("bksp", "delete"); ("ctrl+u", "clear") ];
  let lines = List.mapi (fun index text_line -> text text_line |> color (if index = 0 then Name else Text)) !committed in
  add (input line "~$");
  column () |> padding Small |> gap Medium
  |> children
       [ text (Printf.sprintf "%d of %d characters" (String.length (Qubix.field_text line)) limit); column () |> gap Small |> children lines ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Text entry";
      category = Input;
      file = "text_entry";
      terms = [ "drawTextField"; "typing"; "field"; "input" ];
      use_case = "Typing into a field. Plain letters type, so they cannot move.";
      keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.";
      result = "The field stops at 30 characters. Committed lines list below, newest first.";
    }
    ~handle_key view
