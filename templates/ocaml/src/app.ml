(* The app: the demo catalogue of the Qubix kit. Change it into your own app.
   The catalogue draws its frames itself, so it mounts with App.mount_render; an app whose
   screens return a Qubix.Screen.t mounts with App.mount instead. *)

open Catalogue_app

let () =
  Qubix.App.mount_render ~init:Catalogue.create
    ~update:(fun catalogue key -> (catalogue, if Catalogue.handle_key catalogue key then Qubix.Action.Quit else Qubix.Action.Stay))
    ~render:Catalogue.render ~tick_interval:Catalogue.tick_interval
    ~tick:(fun catalogue elapsed_ms ->
      Catalogue.tick catalogue elapsed_ms;
      (catalogue, Qubix.Action.Stay))
    ()
