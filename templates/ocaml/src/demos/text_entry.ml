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

(* The field gets every key first, releases too: while a word is spelled in Pinyin, Enter and Esc
   are its own. The keys it leaves act once for each press. *)
let handle_key (key : Qubix.key) : Demo.reply =
  if Qubix.field_key line key <> Ignored || (not key.down) || key.repeat then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then commit ()
    else if key.ctrl && Qubix.character key = Some 'u' then Qubix.field_set_text line "";
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("ent", "commit"); ("bksp", "delete"); ("ctrl+u", "clear") ];
  let lines = List.mapi (fun index text_line -> text text_line |> color (if index = 0 then Name else Text)) !committed in
  add (input line "~$");
  column () |> padding Small |> gap Medium
  |> children
       [ text (Printf.sprintf "%d of %d bytes" (String.length (Qubix.field_text line)) limit); column () |> gap Small |> children lines ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Text entry";
      category = Input;
      kind = Component;
      file = "text_entry";
      api = [ "ui.input"; "TextField"; "drawTextField" ];
      terms = [ "typing"; "field" ];
      use_case = "Typing into a field. Plain letters type, so they cannot move.";
      keys = "Type fxzc: it is text. Ctrl+Space: Pinyin. Ctrl+U clears, Enter commits.";
      result = "The field stops at 30 bytes: a Chinese character takes 3. Committed lines list below.";
    }
    ~handle_key view
