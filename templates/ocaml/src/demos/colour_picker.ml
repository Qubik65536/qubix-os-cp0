(* Colour picker: chooses a colour role, never a literal colour. *)

let states = [| "Normal"; "Contrast"; "Disabled" |]
let roles = [| "main"; "highlight"; "icon"; "name" |]
let state = ref 0
let chosen = ref 0
let result = ref ""

let color_of (theme : Qubix.theme) = function 0 -> theme.main | 1 -> theme.highlight | 2 -> theme.icon | _ -> theme.name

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
    | None ->
        chosen := Control.cycle !chosen (Array.length roles) key;
        result := roles.(!chosen));
    Stay
  end

let render (context : Qubix.context) =
  let theme = context.theme in
  Array.iteri
    (fun index _ ->
      let rect = Qubix.rect (60 + (index * 52)) 56 44 30 in
      Qubix.fill rect (color_of theme index);
      if index = !chosen && !state <> 2 then Qubix.stroke (Qubix.rect (rect.x - 3) (rect.y - 3) (rect.w + 6) (rect.h + 6)) 1 theme.name;
      if !state = 1 then Qubix.text (rect.x + 10) (rect.y + 11) "Aa" theme.background)
    roles;
  Qubix.text 60 100 roles.(!chosen) theme.name;
  Control.frame context ~title:"Colour picker" ~states ~state:!state ~result:!result ~hints:[ ("z/c", "choose") ]

let demo : Demo.t =
  {
    info =
      {
        name = "Colour picker";
        category = Demo.Fields;
        file = "colour_picker";
        terms = [ "color picker"; "colour role"; "accent"; "swatch" ];
        use_case = "Let someone pick a theme colour by its role name.";
        keys = "Z/C chooses a role. F/X: Normal, Contrast and Disabled.";
        result = "The role name names the choice, so it survives a theme change.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
