(* Progress: how much of a known amount of work is done. *)

type state = Normal | Paused | Disabled

let control = Control.make [| (Normal, "Normal"); (Paused, "Paused"); (Disabled, "Disabled") |]
let done_ = ref 60

let handle_key key : Demo.reply =
  match Control.handle_key key with
  | Some reply -> reply
  | None ->
      if Control.step key <> 0 && not (Control.refused control) then begin
        if Control.state control = Paused then control.result <- "It's paused: the value stays."
        else begin
          done_ := Control.adjust !done_ 10 0 100 key;
          control.result <- (if !done_ = 100 then "Copied" else "")
        end
      end;
      Stay

let view () =
  let open Qubix.Ui in
  let caption = Printf.sprintf "%d%%%s" !done_ (if Control.state control = Paused then "  Paused" else "") in
  column () |> fill_width |> gap Medium
  |> children [ text "Copying holiday.mp4" |> color Name; progress !done_ ~caption ~muted:(Control.state control <> Normal) ]
  |> Control.view control ~hints:[ ("Z/C", "-/+") ]

let demo =
  Demo.of_view ~states:(Control.states control)
    {
      name = "Progress";
      category = Feedback;
      kind = Component;
      file = "progress";
      api = [ "ui.progress" ];
      terms = [ "progress bar"; "percent"; "copy" ];
      use_case = "Show work of known size, such as copying a file.";
      keys = "C advances, Z goes back.";
      result = "Paused keeps the known value instead of resetting it.";
    }
    ~handle_key view
