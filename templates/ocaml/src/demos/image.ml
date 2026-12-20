(* Image: a picture with a name, and the name alone when the picture is missing. *)

let states = [| "Normal"; "Missing"; "Disabled" |]
let covers = [| "Platforms"; "Harbour"; "River" |]
let state = ref 0
let chosen = ref 0
let result = ref ""

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Control.change_state !state (Array.length states) key with
    | Some next ->
        state := next;
        result := ""
    | None when Control.step key = 0 -> ()
    | None when !state = 2 -> result := Control.disabled_result
    | None -> chosen := Control.cycle !chosen (Array.length covers) key);
    Stay
  end

(* Mixes two channels, step of steps of the way from one to the other. Whole numbers only, so
   that every language gets the same pixels. *)
let mix from towards step steps = ((from * (steps - step)) + (towards * step)) / steps

(* Picture pixels, one RGB triple each, for a cover of 70 by 70. *)
let pixels = Bytes.create (70 * 70 * 3)

(* A cover, different for each album: a gradient as a picture, with a shape on it. *)
let draw_cover (theme : Qubix.theme) (rect : Qubix.rect) index =
  let ends = [| (theme.main, theme.highlight); (theme.icon, theme.main); (theme.tile, theme.highlight) |] in
  let from, towards = ends.(index) in
  for row = 0 to 69 do
    for column = 0 to 69 do
      (* Down, across, or along the diagonal. *)
      let step = match index with 0 -> row | 1 -> column | _ -> (row + column) / 2 in
      List.iteri
        (fun channel shift ->
          let value = mix ((from lsr shift) land 0xFF) ((towards lsr shift) land 0xFF) step 69 in
          Bytes.set pixels ((((row * 70) + column) * 3) + channel) (Char.chr value))
        [ 16; 8; 0 ]
    done
  done;
  Qubix.image rect pixels;
  let x = float_of_int rect.x and y = float_of_int rect.y in
  match index with
  | 0 -> Qubix.polygon [| x +. 10.0; y +. 60.0; x +. 35.0; y +. 15.0; x +. 60.0; y +. 60.0 |] theme.tile
  | 1 -> Qubix.polygon [| x +. 10.0; y +. 40.0; x +. 60.0; y +. 30.0; x +. 60.0; y +. 60.0; x +. 10.0; y +. 60.0 |] theme.tile
  | _ -> Qubix.polygon [| x +. 35.0; y +. 10.0; x +. 60.0; y +. 35.0; x +. 35.0; y +. 60.0; x +. 10.0; y +. 35.0 |] theme.background

let render (context : Qubix.context) =
  let theme = context.theme in
  let rect = Qubix.rect 125 46 70 70 and name = covers.(!chosen) in
  if !state = 1 then begin
    Qubix.stroke rect 1 theme.main;
    Qubix.text (rect.x + ((rect.w - Qubix.text_width name) / 2)) 77 name theme.name
  end
  else draw_cover theme rect !chosen;
  Qubix.text 210 77 name theme.text;
  Control.frame context ~title:"Image" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "cover") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Image";
        category = Demo.Views;
        file = "image";
        terms = [ "picture"; "cover"; "album art"; "thumbnail"; "Canvas.image"; "pixels" ];
        use_case = "A picture, such as album art, with its name beside it.";
        keys = "Z/C chooses a cover. F/X: Normal, Missing and Disabled.";
        result = "Missing art shows the name in its place. The layout stays.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
