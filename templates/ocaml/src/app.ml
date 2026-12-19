(* The app: the demo catalogue of the Qubix kit. Change it into your own app.
   The kit runs the program and calls these closures through qubix_stubs.c. *)

open Catalogue_app

let catalogue = Catalogue.create ()

let () =
  Callback.register "qubix_handle_key" (fun key -> Catalogue.handle_key catalogue key);
  Callback.register "qubix_render" (fun () -> Catalogue.render catalogue { Qubix.theme = Qubix.theme (); status = Qubix.status () });
  Callback.register "qubix_tick_interval" (fun () -> Option.value (Catalogue.tick_interval catalogue) ~default:(-1));
  Callback.register "qubix_tick" (fun elapsed_ms -> Catalogue.tick catalogue elapsed_ms)
