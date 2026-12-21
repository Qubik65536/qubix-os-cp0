(* Fonts: the three sizes of the kit's monospaced font. *)

let fonts = [| ("kit.small", Qubix.Small); ("kit.mono", Qubix.Mono); ("kit.clock", Qubix.Clock) |]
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
  hints [ ("z/c", "font"); ("esc", "back") ];
  let name, face = fonts.(!chosen) in
  let advance = Qubix.advance face in
  column () |> padding Small |> gap Large
  |> children
       [
         text "14:07 Qubix" |> font face |> color Name;
         column () |> gap Small
         |> children
              [
                text name |> color Highlight;
                text (Printf.sprintf "advance %d  cap height %d" advance (Qubix.cap_height face));
                text (Printf.sprintf "%d characters a line" (Qubix.width / advance));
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
      use_case = "One typeface in three sizes: small labels, body text and the big clock.";
      keys = "Z/C switches between small, mono and clock.";
      result = "Mono fits 40 characters on a line. Measures stay the same at every scale.";
    }
    ~handle_key view
