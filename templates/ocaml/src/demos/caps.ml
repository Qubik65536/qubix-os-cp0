(* Caps: which add-on board is on the device, LoRa, CC1101 or none. *)

(* Each cap, in the order the status numbers them: its name and what it unlocks. *)
let caps =
  [| ("No Cap", "Network, SSH and the Other Tools"); ("LoRa Cap", "Messages, Radio and GPS"); ("CC1101 Cap", "Sub-GHz Listener and NFC") |]

let handle_key (key : Qubix.key) : Demo.reply = if key.down && Qubix.is key Qubix.Key.esc then Leave else Stay

let view () =
  let open Qubix.Ui in
  hint "Esc" "Back";
  let current = (Qubix.status ()).cap in
  let shown index (name, unlocks) =
    column () |> children [ text name |> color (if index = current then Highlight else Name); text unlocks |> font Small ]
  in
  column () |> grow |> padding Small
  |> children
       [
         column () |> gap Medium |> children (Array.to_list (Array.mapi shown caps));
         spacer ();
         text "Switch the cap in the emulator panel." |> wrap;
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Caps";
      category = Runtime;
      kind = Helper;
      file = "caps";
      api = [ "Context.status" ];
      terms = [ "cap"; "lora"; "cc1101"; "hardware" ];
      use_case = "Some apps need a cap. Show what works with the one attached.";
      keys = "Switch caps in the emulator panel.";
      result = "The highlighted line follows the cap event on the next frame.";
    }
    ~handle_key view
