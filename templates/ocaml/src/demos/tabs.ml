(* Tabs: several documents in one place. Ctrl+Tab moves to the next. *)

let states = [| "Normal"; "Modified"; "Disabled" |]
let documents = [| "main"; "notes"; "log" |]
let state = ref 0
let current = ref 0
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let next = Qubix.is key Qubix.Key.tab && key.ctrl in
    (match Control.change_state !state (Array.length states) key with
    | Some state_next ->
        state := state_next;
        result := ""
    | None when (not next) && Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        let count = Array.length documents in
        current := if next then (!current + 1) mod count else Control.cycle !current count key;
        result := "");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index name ->
      let rect = Qubix.rect (20 + (index * 94)) 52 90 20 in
      let chosen = index = !current in
      Qubix.fill rect (if chosen then theme.selected_tile else theme.tile);
      let label = name ^ (if !state = 1 && index = 1 then "*" else "") in
      Qubix.text (rect.x + 8) (rect.y + 6) label
        (if !state = 2 then theme.wallpaper else if chosen && theme.selected_fill then theme.text_on_main else theme.name))
    documents;
  Qubix.stroke (Qubix.rect 20 72 280 50) 1 theme.main;
  Qubix.text 30 90 documents.(!current) theme.text;
  Control.frame context ~title:"Tabs" ~states ~state:!state ~result:!result ~hints:[ ("ctrl+tab", "next"); ("z/c", "move") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Tabs";
        category = Demo.Navigation;
        file = "tabs";
        terms = [ "documents"; "ctrl+tab"; "pages" ];
        use_case = "Several documents or views in one place, as in Editor.";
        keys = "Ctrl+Tab or Z/C switches. F/X: Normal, Modified and Disabled.";
        result = "An asterisk marks a modified document.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
