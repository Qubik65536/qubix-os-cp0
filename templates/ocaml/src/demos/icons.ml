(* Icons: the kit's 24 by 24 icons, one at a time at its real size. *)

let shown = ref 0

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Qubix.icon_count () in
    (match Qubix.nav key with
    | Some (Left | Up) -> shown := (!shown + count - 1) mod count
    | Some (Right | Down) -> shown := (!shown + 1) mod count
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Browse"); ("Esc", "Back") ];
  (* Centred on the screen, not scaled: icons are drawn pixel for pixel. The space above and the
     names below share the room, so the icon stays in the middle. *)
  column () |> grow |> alignment Center
  |> children
       [
         spacer ();
         icon !shown |> color Icon;
         column () |> grow |> alignment Center |> padding_top Medium |> gap Small
         |> children [ text (Qubix.icon_name !shown) |> color Name; text (Printf.sprintf "%d of %d" (!shown + 1) (Qubix.icon_count ())) ];
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Icons";
      category = Style;
      kind = Component;
      file = "icons";
      api = [ "ui.icon"; "Icon" ];
      terms = [ "icon.draw"; "kit/assets/icons"; "icon.txt" ];
      use_case = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.";
      keys = "Z/C browses every icon.";
      result = "Each icon is centred at 24 by 24 and drawn in the icon role.";
    }
    ~handle_key view
