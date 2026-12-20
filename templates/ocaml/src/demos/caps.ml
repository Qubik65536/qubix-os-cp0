(* Caps: which add-on board is on the device, LoRa, CC1101 or none. *)

(* In the order of the cap numbers: 0 none, 1 LoRa, 2 CC1101. *)
let caps =
  [ ("no cap", "Network, SSH and the other tools"); ("LoRa cap", "Messages, Radio and GPS"); ("CC1101 cap", "Sub-GHz listener and NFC") ]

let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let render (context : Qubix.context) =
  let theme = context.theme in
  List.iteri
    (fun index (name, unlocks) ->
      let y = 28 + (index * 34) in
      Qubix.text Ui.left y name (if index = context.status.cap then theme.highlight else theme.name);
      Qubix.text_in Qubix.Small Ui.left (y + 14) unlocks theme.text)
    caps;
  ignore (Ui.paragraph 132 "Switch the cap in the emulator panel." theme.text);
  Qubix.title_bar "caps";
  Qubix.hint_bar [ ("esc", "back") ] 0 0

let demo : Demo.t =
  {
    info =
      {
        name = "Caps";
        category = Demo.Runtime;
        file = "caps";
        terms = [ "cap"; "lora"; "cc1101"; "hardware" ];
        use_case = "Some apps need a cap. Show what works with the one attached.";
        keys = "Switch caps in the emulator panel.";
        result = "The highlighted line follows the cap event on the next frame.";
      };
    handle_key;
    render;
    tick_interval = Demo.resting;
    tick = Demo.no_tick;
  }
