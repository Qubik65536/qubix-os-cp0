(* The licences that go along with a program: packaging/licences/parts.txt lists what is inside, and for whom. *)

type part = { needed_by : string list; title : string; path : string }

(* A line is: who needs it, separated by spaces | the title | the file. *)
let part_of line =
  match List.map String.trim (String.split_on_char '|' line) with
  | [ needed_by; title; path ] -> { needed_by = String.split_on_char ' ' needed_by; title; path }
  | _ -> failwith ("packaging/licences/parts.txt has a line without three parts: " ^ line)

let parts ~read =
  String.split_on_char '\n' (read "packaging/licences/parts.txt")
  |> List.filter (fun line -> line <> "" && line.[0] <> '#')
  |> List.map part_of

let titled title text = Printf.sprintf "=== %s ===\n\n%s\n" title (String.trim text)

(* The licences of the parts that any of [needs] has, each below its title. *)
let text ~read needs =
  parts ~read
  |> List.filter (fun part -> List.exists (fun need -> List.mem need part.needed_by) needs)
  |> List.map (fun part -> titled part.title (read part.path))
  |> String.concat "\n\n"
