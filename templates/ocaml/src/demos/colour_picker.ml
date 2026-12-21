(* Colour picker: chooses a colour role, never a literal colour. *)

type state = Normal | Contrast | Disabled

let control = Control.make [| (Normal, "Normal"); (Contrast, "Contrast"); (Disabled, "Disabled") |]
let roles = Qubix.Ui.[| (Main, "main"); (Highlight, "highlight"); (Icon, "icon"); (Name, "name") |]
let sample = "Aa"
let chosen = Qubix.Tabs_state.make ()

(* A role's colour, framed when it is the chosen one. Contrast shows text in the background
   colour on it; otherwise an empty box of the same size keeps every swatch one size. *)
let swatch role ~contrast ~chosen =
  let open Qubix.Ui in
  let inside =
    if contrast then text sample |> color Background else box () |> size (Qubix.text_width sample) (Qubix.line_height Mono)
  in
  let frame = row () |> padding Tiny |> child (row () |> padding_x Large |> padding_y Medium |> background role |> child inside) in
  if chosen then border Name frame else frame

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        ignore (Qubix.Tabs_state.handle_key chosen key (Array.length roles));
        control.result <- snd roles.(chosen.selected)
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let shown index (role, _) = swatch role ~contrast:(Control.state control = Contrast) ~chosen:(index = chosen.selected) in
  column () |> gap Medium |> disabled (Control.disabled control)
  |> children [ row () |> gap Small |> children (Array.to_list (Array.mapi shown roles)); text (snd roles.(chosen.selected)) |> color Name ]
  |> Control.view control ~hints:[ ("z/c", "choose") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Colour picker";
      category = Fields;
      kind = Recipe;
      file = "colour_picker";
      api = [ "Role"; "TabsState" ];
      terms = [ "color picker"; "colour role"; "accent"; "swatch" ];
      use_case = "Let someone pick a theme colour by its role name.";
      keys = "Z/C chooses a role.";
      result = "The role name names the choice, so it survives a theme change.";
    }
    ~handle_key view
