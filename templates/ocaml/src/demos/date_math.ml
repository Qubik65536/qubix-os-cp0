(* Date math: days since 1970 to a date and its weekday. *)

(* Dec 18, 2026, as days since Jan 1, 1970. *)
let days = ref 20805

let handle_key (key : Qubix.key) : Demo.reply =
  if not key.down then Stay
  else if Qubix.is key Qubix.Key.esc then Leave
  else begin
    (match Qubix.nav key with
    | Some Left -> days := max 0 (!days - 1)
    | Some Right -> incr days
    | Some Up -> days := !days + 365
    | Some Down -> days := max 0 (!days - 365)
    | Some (Enter | Back) | None -> ());
    Stay
  end

let view () =
  let open Qubix.Ui in
  hints [ ("Z/C", "Day"); ("F/X", "Year"); ("Esc", "Back") ];
  let date = Qubix.date_from_days !days in
  (* The clock font has digits only; a date has letters. *)
  column () |> padding Small |> gap Large
  |> children
       [
         column () |> gap Medium |> children [ text (Qubix.date_print date) |> color Name; text (Qubix.date_weekday date) |> color Highlight ];
         column () |> gap Small
         |> children
              [
                text (Printf.sprintf "Day %d Since Jan 1, 1970" !days);
                text (Printf.sprintf "%04d-%02d-%02d" date.year date.month date.day);
              ];
       ]
  |> add

let demo =
  Demo.of_view
    {
      name = "Date Math";
      category = Runtime;
      kind = Helper;
      file = "date_math";
      api = [ "Date"; "Date.fromDays" ];
      terms = [ "weekday"; "print"; "calendar" ];
      use_case = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.";
      keys = "Z/C moves a day. F/X moves 365 days.";
      result = "Feb 29 appears in leap years only. The weekday follows.";
    }
    ~handle_key view
