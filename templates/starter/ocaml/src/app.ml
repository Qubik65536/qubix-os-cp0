(* Opens the counter as the root screen. To open a menu instead, mount another root here. *)

open Screens

let () = Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()
