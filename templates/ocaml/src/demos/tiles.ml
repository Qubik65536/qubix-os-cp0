(* Tiles: a full Home grid, six tiles a page, with the same movement as Home. *)

let apps =
  Qubix.Icon.
    [|
      (settings, "settings");
      (files, "files");
      (terminal, "terminal");
      (network, "network");
      (ssh, "ssh");
      (keyboard, "keyboard");
      (gps, "gps");
      (messages, "messages");
      (listener, "listener");
      (nfc, "nfc");
    |]

let selected = ref 0
let opened = ref false

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if !opened then begin
    if Qubix.is key Qubix.Key.esc then opened := false;
    Stay
  end
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    if Qubix.is key Qubix.Key.enter then opened := true;
    (match Ui.direction key with Some towards -> selected := Ui.turn_page !selected towards (Array.length apps) | None -> ());
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  if !opened then begin
    Qubix.title_bar (snd apps.(!selected));
    ignore (Ui.paragraph 40 "A placeholder for the app. Esc returns to the same tile." theme.name);
    Qubix.hint_bar [ ("esc", "back") ] 0 0
  end
  else begin
    let page = !selected / Ui.per_page in
    let first = page * Ui.per_page in
    Array.iteri
      (fun index (icon, name) ->
        if index >= first && index < first + Ui.per_page then Qubix.tile (Ui.tile_rect (index - first)) icon name (index = !selected))
      apps;
    Qubix.title_bar "qubix@cp0:~$";
    Qubix.hint_bar [ ("ent", "open"); ("fxzc", "move"); ("esc", "back") ] ((Array.length apps + Ui.per_page - 1) / Ui.per_page) page
  end

let demo : Demo.t =
  {
    info =
      {
        name = "Tiles";
        category = Demo.Widgets;
        file = "tiles";
        terms = [ "drawTile"; "grid"; "home" ];
        use_case = "A launcher-style grid: big targets that four keys reach.";
        keys = "F/X/Z/C move, also across the page edge. Enter opens a placeholder, Esc returns.";
        result = "A short last row ends at its last tile. The selection survives the placeholder.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
