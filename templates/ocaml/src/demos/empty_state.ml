(* Empty state: what a list says when nothing is in it, and how to get out of it. *)

let names = [ "settings"; "files"; "terminal"; "network" ]
let query = ref "zz"

let contains text part =
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else
    match Qubix.character key with
    | Some character ->
        if (not key.ctrl) && String.length !query < 24 then query := !query ^ String.make 1 character;
        Stay
    | None ->
        if Qubix.is key Qubix.Key.esc then Leave
        else begin
          if Qubix.is key Qubix.Key.backspace && !query <> "" then query := String.sub !query 0 (String.length !query - 1);
          Stay
        end

let render (context : Qubix.context) =
  let theme = context.theme in
  Qubix.text_field (Qubix.rect 4 22 312 23) "~$" !query;
  let shown = List.filter (fun name -> contains name !query) names in
  List.iteri (fun row name -> Qubix.list_item (Qubix.rect 4 (48 + (row * 26)) 312 26) Qubix.Icon.none name (row = 0)) shown;
  if shown = [] then begin
    Qubix.text 12 58 "no app has this in its name" theme.text;
    ignore (Ui.paragraph 80 "Say what is missing and how to fix it: Backspace clears the filter." theme.name)
  end;
  Qubix.title_bar "find";
  Qubix.hint_bar [ ("bksp", "clear"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Empty state";
        category = Demo.Widgets;
        file = "empty_state";
        terms = [ "empty"; "no results"; "nothing found" ];
        use_case = "A list with nothing to show still explains itself and offers the way back.";
        keys = "Backspace clears the filter and the list returns. Type to empty it again.";
        result = "The message replaces the rows. The text field keeps what you typed.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
