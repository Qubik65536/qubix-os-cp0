(* List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter. *)

let names = [ "settings"; "files"; "terminal"; "network"; "ssh"; "keyboard"; "gps"; "messages"; "listener"; "nfc" ]
let rows = 4
let query = ref ""
let selected = ref 0
let opened = ref None

let contains text part =
  let n = String.length text and m = String.length part in
  let rec at i = i + m <= n && (String.sub text i m = part || at (i + 1)) in
  at 0

(* The names that contain the query. Names that start with it come first. *)
let matches () =
  let starts name = String.starts_with ~prefix:!query name in
  List.filter starts names @ List.filter (fun name -> (not (starts name)) && contains name !query) names

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if !opened <> None then begin
    if Qubix.is key Qubix.Key.esc then opened := None;
    Stay
  end
  else
    let found = matches () in
    match Qubix.character key with
    | Some character ->
        if String.length !query < 24 && not (key.ctrl || key.alt) then begin
          query := !query ^ String.make 1 character;
          selected := 0
        end;
        Stay
    | None ->
        if Qubix.is key Qubix.Key.esc then Leave
        else begin
          if Qubix.is key Qubix.Key.backspace && !query <> "" then begin
            query := String.sub !query 0 (String.length !query - 1);
            selected := 0
          end
          else if Qubix.is key Qubix.Key.up then selected := max 0 (!selected - 1)
          else if Qubix.is key Qubix.Key.down && !selected + 1 < List.length found then incr selected
          else if Qubix.is key Qubix.Key.enter && found <> [] then opened := Some (List.nth found !selected);
          Stay
        end

let render (context : Qubix.context) =
  let theme = context.theme in
  match !opened with
  | Some name ->
      Qubix.title_bar name;
      ignore (Ui.paragraph 40 "A placeholder. Esc returns with the query and the selection kept." theme.name);
      Qubix.hint_bar [ ("esc", "back") ] 0 0
  | None ->
      Qubix.text_field (Qubix.rect 4 22 312 23) "~$" !query;
      let found = matches () in
      let first = max 0 (!selected + 1 - rows) in
      List.iteri
        (fun position name ->
          if position >= first && position < first + rows then
            Qubix.list_item (Qubix.rect 4 (48 + ((position - first) * 26)) 312 26) Qubix.Icon.none name (position = !selected))
        found;
      if found = [] then Qubix.text 12 58 "no app has this in its name" theme.text;
      Qubix.title_bar "find";
      Qubix.hint_bar [ ("ent", "open"); ("fn+f/x", "move"); ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "List";
        category = Demo.Widgets;
        file = "list_screen";
        terms = [ "drawListItem"; "drawTextField"; "search"; "filter" ];
        use_case = "A long list that you narrow down by typing, like Search.";
        keys = "Type to filter. Fn+F and Fn+X move, because plain letters type. Enter opens.";
        result = "Names that start with the text come first. The fifth match scrolls into view.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
