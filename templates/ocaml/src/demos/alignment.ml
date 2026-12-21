(* Alignment: text from the left, centred, or from the right. *)

let sample = "Battery 82%"
let side = ref (Qubix.Ui.Start : Qubix.Ui.justify)

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some Left -> side := Qubix.Ui.(if !side = End then Center else Start)
    | Some Right -> side := Qubix.Ui.(if !side = Start then Center else End)
    | _ -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("z/c", "align"); ("esc", "back") ];
  let code = match !side with Center -> "x + (width - text width) / 2" | End -> "ends at the right edge" | Start | Between -> "starts at x" in
  column () |> padding Large |> gap Large
  |> children
       [
         row () |> height row_height |> alignment Center |> justify !side |> padding_x Medium |> border Main |> child (text sample |> color Name);
         text code |> color Highlight;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Alignment";
      category = Style;
      kind = Helper;
      file = "alignment";
      api = [ "Justify"; "Align" ];
      terms = [ "drawRightAligned"; "measure"; "centre"; "center" ];
      use_case = "Numbers line up on the right, titles on the left, single words in the middle.";
      keys = "Z/C moves the text left, centre and right.";
      result = "measure gives the width, so centring is plain arithmetic.";
    }
    ~handle_key view
