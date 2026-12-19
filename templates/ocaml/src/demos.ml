(* The index of demos, in catalogue order within each category.

   To remove a demo, delete its file in src/demos and its line here. A file named list.ml would
   hide OCaml's own List module, so the List demo lives in list_screen.ml. *)

let all : Demo.t list =
  [
    (* Widgets *)
    Title_bar.demo;
    Key_hints.demo;
    Page_dots.demo;
    Tiles.demo;
    List_screen.demo;
    Empty_state.demo;
    (* Runtime *)
    Motion.demo;
    (* Recipes *)
    Arithmetic.demo;
    (* Fields *)
    Slider.demo;
    (* Views *)
    Dialog.demo;
  ]
