(* Skeleton: grey rows in the shape of the content, while it loads. *)

let states = [| "Normal"; "No results"; "Disabled" |]
let files = [| "notes.txt"; "photo.jpg"; "track.mp3" |]
let state = ref 0
let loaded = ref false
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        loaded := false;
        result := ""
    | None when not (Qubix.is key Qubix.Key.enter) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        loaded := not !loaded;
        result := if !loaded then "Loaded" else "Loading");
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index name ->
      let y = 50 + (index * 24) in
      (* The same rows in both states, so nothing jumps when the content arrives. *)
      if not !loaded then begin
        Qubix.fill (Qubix.rect Ui.left (y + 4) (120 - (index * 20)) 10) theme.tile;
        Qubix.fill (Qubix.rect 250 (y + 4) 50 10) theme.tile
      end
      else if !state <> 1 then begin
        Qubix.text Ui.left (y + 4) name theme.name;
        Qubix.text 250 (y + 4) "2 KB" theme.text
      end)
    files;
  if !loaded && !state = 1 then Qubix.text Ui.left 54 "This folder is empty." theme.text;
  Control.frame context ~title:"Skeleton" ~states ~state:!state ~result:!result ~hints:[ ("ent", "load") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Skeleton";
        category = Demo.Feedback;
        file = "skeleton";
        terms = [ "loading"; "placeholder"; "shimmer"; "empty" ];
        use_case = "Rows that are on their way, such as a folder being read.";
        keys = "Enter loads or unloads. F/X: Normal, No results and Disabled.";
        result = "Rows keep their places when content arrives. Empty says so.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
