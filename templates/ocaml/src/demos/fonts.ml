(* Fonts: the three sizes of the kit's monospaced font. *)

(* Each font, a sample that it can draw whole, and the characters it has. *)
let fonts =
  [|
    ("kit.small", Qubix.Small, "14:07 Qubix", "has ASCII and Chinese.");
    ("kit.mono", Qubix.Mono, "14:07 Qubix", "has ASCII and Chinese.");
    ("kit.clock", Qubix.Clock, "14:07", "has 0 to 9 and : only.");
  |]

let chosen = ref 1

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    let count = Array.length fonts in
    (match Qubix.nav key with
    | Some (Left | Up) -> chosen := (!chosen + count - 1) mod count
    | Some (Right | Down) -> chosen := (!chosen + 1) mod count
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Font"); ("Esc", "Back") ];
  let name, face, sample, has = fonts.(!chosen) in
  let advance = Qubix.advance face in
  column () |> padding Small |> gap Large
  |> children
       [
         text sample |> font face |> color Name;
         column () |> gap Small
         |> children
              [
                text (name ^ ", " ^ has) |> color Highlight;
                text (Printf.sprintf "Advance %d  Cap Height %d" advance (Qubix.cap_height face));
                text (Printf.sprintf "%d Characters a Line" (Qubix.width / advance));
              ];
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Fonts";
      category = Style;
      kind = Helper;
      file = "fonts";
      api = [ "mono"; "small"; "clock"; "Font" ];
      terms = [ "measure"; "text" ];
      use_case = "Write with one typeface in three sizes: small labels, body text and the big clock.";
      keys = "Z/C switches between small, mono and clock.";
      result = "Mono fits 40 characters a line. Clock has digits and : only.";
    }
    ~handle_key view
