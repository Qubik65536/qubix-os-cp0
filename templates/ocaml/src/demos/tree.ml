(* Tree: folders that open in place, with empty folders shown as empty. *)

let states = [| "Normal"; "Empty folder"; "Disabled" |]
let state = ref 0
let opened = [| true; false |]
let selected = ref 0
let result = ref ""

(* The visible rows: folders, and the files of open ones. Files start with spaces. *)
let rows () =
  let files = [| [ "  main.zig"; "  ui.zig" ]; (if !state = 1 then [ "  (empty)" ] else [ "  guide.md" ]) |] in
  List.concat (List.mapi (fun index folder -> folder :: (if opened.(index) then files.(index) else [])) [ "src"; "docs" ])

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when not (Control.acts key) -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None ->
        let shown = rows () in
        selected := Control.cycle !selected (List.length shown) key;
        let row = List.nth shown !selected in
        if Qubix.is key Qubix.Key.enter && row.[0] <> ' ' then begin
          let folder = if row = "src" then 0 else 1 in
          opened.(folder) <- not opened.(folder);
          selected := min !selected (List.length (rows ()) - 1)
        end);
    Stay
  end

let render (context : Qubix.context) =
  List.iteri
    (fun index row -> Qubix.list_item (Qubix.rect 4 (44 + (index * 17)) 312 17) Qubix.Icon.none row (index = !selected && !state <> 2))
    (rows ());
  Control.frame context ~title:"Tree" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "move"); ("ent", "open") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Tree";
        category = Demo.Data;
        file = "tree";
        terms = [ "folders"; "hierarchy"; "outline"; "files" ];
        use_case = "Things inside things, such as folders.";
        keys = "Z/C moves, Enter opens or closes a folder. F/X: Normal, Empty folder.";
        result = "An empty folder says so instead of showing nothing.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
