(* Counter: a number that Z and C change, and a question before Enter resets it. *)

open Qubix

type model = { value : int; question : Confirmation.t option }
type command = Less | More | Reset | Leave

let init () = { value = 7; question = None }

let keys =
  Bindings.group
    (Bindings.make
       [
         Binding.repeatable Less Left "-";
         Binding.repeatable More Right "+";
         Binding.press Reset Enter "reset";
         Binding.press Leave Back "back";
       ])
    Less More "count"

let update model key =
  match model.question with
  | Some question -> (
      (* The Esc that closes the question can't also leave the counter. *)
      match Confirmation.update question key with
      | Pending next -> ({ model with question = Some next }, Action.Stay)
      | Cancelled -> ({ model with question = None }, Action.Stay)
      | Confirmed -> ({ value = 0; question = None }, Action.Stay))
  | None -> (
      match Bindings.match_key keys key with
      | Some Less -> ({ model with value = max 0 (model.value - 1) }, Action.Stay)
      | Some More -> ({ model with value = min 65535 (model.value + 1) }, Action.Stay)
      | Some Reset ->
          (* Keep starts selected, so a second Enter keeps the count. *)
          let question = Confirmation.make ~message:"Reset the count to 0?" ~cancel:"Keep" ~confirm:"Reset" ~default:Cancel () in
          ({ model with question = Some question }, Action.Stay)
      | Some Leave -> (model, Action.Back)
      | None -> (model, Action.Stay))

let view b model =
  let count = Builder.text b (string_of_int model.value) |> Ui.font Clock in
  let label = Builder.text b "count" |> Ui.color Muted in
  let body = Ui.column () |> Ui.children [ count; label ] |> Ui.gap Medium |> Ui.center |> Ui.grow in
  Screen.make ~title:"counter" ~body ~hints:(Bindings.hints keys) ?modal:(Option.map (Builder.dialog b) model.question) ()
