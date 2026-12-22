(* Image: a picture with a name, and the name alone when the picture is missing. *)

type state = Normal | Missing | Disabled

let control = Control.make [| (Normal, "Normal"); (Missing, "Missing"); (Disabled, "Disabled") |]
let covers = [| "Platforms"; "Harbour"; "River" |]

(* A cover is this many pixels square. *)
let side = 70

let chosen = ref 0

(* Mixes two channels, step of steps of the way from one to the other. Whole numbers only, so
   that every language gets the same pixels. *)
let mix from towards step steps = ((from * (steps - step)) + (towards * step)) / steps

(* Picture pixels, one RGB triple each, for one cover. *)
let pixels = Bytes.create (side * side * 3)

(* A cover, different for each album: a gradient as a picture, with a shape on it. *)
let draw_cover index (rect : Qubix.rect) (theme : Qubix.theme) =
  let ends = [| (theme.main, theme.highlight); (theme.icon, theme.main); (theme.tile, theme.highlight) |] in
  let from, towards = ends.(index) in
  for row = 0 to side - 1 do
    for column = 0 to side - 1 do
      (* Down, across, or along the diagonal. *)
      let step = match index with 0 -> row | 1 -> column | _ -> (row + column) / 2 in
      List.iteri
        (fun channel shift ->
          let value = mix ((from lsr shift) land 0xFF) ((towards lsr shift) land 0xFF) step (side - 1) in
          Bytes.set pixels ((((row * side) + column) * 3) + channel) (Char.chr value))
        [ 16; 8; 0 ]
    done
  done;
  Qubix.image rect pixels;
  let x = float_of_int rect.x and y = float_of_int rect.y in
  match index with
  | 0 -> Qubix.polygon [| x +. 10.0; y +. 60.0; x +. 35.0; y +. 15.0; x +. 60.0; y +. 60.0 |] theme.tile
  | 1 -> Qubix.polygon [| x +. 10.0; y +. 40.0; x +. 60.0; y +. 30.0; x +. 60.0; y +. 60.0; x +. 10.0; y +. 60.0 |] theme.tile
  | _ -> Qubix.polygon [| x +. 35.0; y +. 10.0; x +. 60.0; y +. 35.0; x +. 35.0; y +. 60.0; x +. 10.0; y +. 35.0 |] theme.background

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then chosen := Control.cycle !chosen (Array.length covers) key;
      Stay

let view () =
  let open Qubix.Ui in
  let name = covers.(!chosen) in
  (* Missing art keeps its place, with the name in it. *)
  let cover =
    if Control.state control = Missing then box () |> size side side |> border Main |> center |> child (text name |> color Name)
    else paint (draw_cover !chosen) |> size side side
  in
  (* The cover stays in the middle; the name follows it. *)
  row () |> fill_width |> alignment Center |> disabled (Control.disabled control)
  |> children [ spacer (); cover; row () |> grow |> padding_left Large |> child (text name) ]
  |> Control.view control ~hints:[ ("Z/C", "Cover") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Image";
      category = Views;
      kind = Recipe;
      file = "image";
      api = [ "Canvas.image"; "Canvas.fillPolygon"; "ui.paint" ];
      terms = [ "picture"; "cover"; "album art"; "thumbnail"; "pixels" ];
      use_case = "Show a picture, such as album art, with its name beside it.";
      keys = "Z/C chooses a cover.";
      result = "Missing art shows the name in its place. The layout stays.";
    }
    ~handle_key view
