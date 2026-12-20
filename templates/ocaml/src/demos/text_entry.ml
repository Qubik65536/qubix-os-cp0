(* Text entry: a field where plain letters type, with Backspace and a line to commit. *)

let capacity = 30
let line = ref ""

(* The newest line goes first. *)
let committed = ref []

let add character = if String.length !line < capacity then line := !line ^ String.make 1 character

let commit () =
  if !line <> "" then begin
    committed := List.filteri (fun index _ -> index < 3) (!line :: !committed);
    line := ""
  end

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else
    match Qubix.character key with
    | Some character ->
        if String.length !line < capacity && (not key.ctrl) && not key.alt then add character
        else if key.ctrl && character = 'u' then line := "";
        Stay
    | None ->
        if Qubix.is key Qubix.Key.esc then Leave
        else begin
          if Qubix.is key Qubix.Key.space then add ' '
          else if Qubix.is key Qubix.Key.backspace then begin
            if !line <> "" then line := String.sub !line 0 (String.length !line - 1)
          end
          else if Qubix.is key Qubix.Key.enter then commit ();
          Stay
        end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text_field (Qubix.rect 4 22 312 23) "~$" !line;
  Qubix.text Ui.left 52 (Printf.sprintf "%d of %d characters" (String.length !line) capacity) theme.text;
  List.iteri (fun index text -> Qubix.text Ui.left (74 + (index * 18)) text (if index = 0 then theme.name else theme.text)) !committed;
  Qubix.title_bar "text entry";
  Qubix.hint_bar [ ("ent", "commit"); ("bksp", "delete"); ("ctrl+u", "clear") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Text entry";
        category = Demo.Input;
        file = "text_entry";
        terms = [ "drawTextField"; "typing"; "field"; "input" ];
        use_case = "Typing into a field. Plain letters type, so they cannot move.";
        keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.";
        result = "The field stops at 30 characters. Committed lines list below, newest first.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
