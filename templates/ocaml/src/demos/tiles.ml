(* Tiles: a full Home grid, six tiles a page, with the same movement as Home. *)

let apps =
  let open Qubix.Icon in
  [|
    (settings, "Settings");
    (files, "Files");
    (terminal, "Terminal");
    (network, "Network");
    (ssh, "SSH");
    (keyboard, "Keyboard");
    (gps, "GPS");
    (messages, "Messages");
    (listener, "Listener");
    (nfc, "NFC");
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

(* Two rows of three, spaced as on Home. *)
let grid () =
  let open Qubix.Ui in
  let first = !selected / Ui.per_page * Ui.per_page in
  let last = min (first + Ui.per_page) (Array.length apps) in
  let tile_at index =
    let icon, name = apps.(index) in
    tile icon name ~selected:(index = !selected)
  in
  let row_from start =
    row () |> gap (Px screen_gap) |> children (List.init (min Ui.columns (last - start)) (fun offset -> tile_at (start + offset)))
  in
  column () |> gap Small |> children (List.init ((last - first + Ui.columns - 1) / Ui.columns) (fun line -> row_from (first + (line * Ui.columns))))

let view () =
  let open Qubix.Ui in
  if !opened then begin
    title (snd apps.(!selected));
    hint "Esc" "Back";
    text "This is a placeholder for the app. Esc returns to the same tile." |> wrap |> color Name |> padding Medium |> add
  end
  else begin
    title "qubix@cp0:~$";
    hints [ ("Ent", "Open"); ("FXZC", "Move"); ("Esc", "Back") ];
    pages ((Array.length apps + Ui.per_page - 1) / Ui.per_page) (!selected / Ui.per_page);
    add (grid ())
  end

let demo =
  Demo.of_view
    {
      name = "Tiles";
      category = Widgets;
      kind = Component;
      file = "tiles";
      api = [ "ui.tile"; "drawTile"; "ui.pages" ];
      terms = [ "grid"; "home" ];
      use_case = "Show a launcher-style grid: big targets that four keys reach.";
      keys = "F/X/Z/C move, across the page edge too. Enter opens, Esc returns.";
      result = "A short last row ends at its last tile. The selection survives the placeholder.";
    }
    ~handle_key view
