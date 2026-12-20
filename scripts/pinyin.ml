(* Makes the kit's Pinyin dictionary and the Chinese pixel font that draws its characters.

     ocaml scripts/pinyin.ml rawdict_utf16_65105_freq.txt \
       fusion-pixel-12px-monospaced-zh_hans.bdf kit/assets

   The first file is the dictionary of the Android Open Source Project's Pinyin input method
   (packages/inputmethods/PinyinIME, jni/data), Apache 2.0. The second is Fusion Pixel Font,
   12 px, monospaced, Simplified Chinese, as BDF, SIL OFL 1.1. README.md says where both are.

   It writes two files:

   pinyin/words.txt, one line for each spelling, sorted by spelling so that the kit can find a
   line by binary search:

       shijie 世界9师姐6时节6视界5

   The spelling is the syllables without spaces. Each word ends in a digit from 0 to 9, its
   weight: how common it is, on a logarithmic scale. Words come in order of weight.

   fonts/qubix-han-12.font, the glyphs of every character in the dictionary and of Chinese
   punctuation, nothing else. Its format, numbers little-endian:

       "QH1", cell width, cell height, ascent (pixels above the baseline), glyph count (2 bytes)
       then each code point, 3 bytes, in ascending order
       then each glyph, cell width times cell height bits, row by row, first bit highest

   Only the characters of GB 2312 and common words are kept, so that both files stay small. *)

let word_minimum = 400.0
let cell = 12
let ascent = 10

(* Punctuation that Chinese text uses, drawn two cells wide like the characters. *)
let punctuation = "，。、；：？！“”‘’（）《》〈〉【】「」『』…—～·￥　"

let read_file path = In_channel.with_open_bin path In_channel.input_all

let utf8_of_utf16le text =
  let buffer = Buffer.create (String.length text) in
  let rec go index =
    if index + 1 < String.length text then begin
      let decoded = String.get_utf_16le_uchar text index in
      let code = Uchar.utf_decode_uchar decoded in
      if Uchar.to_int code <> 0xFEFF then Buffer.add_utf_8_uchar buffer code;
      go (index + Uchar.utf_decode_length decoded)
    end
  in
  go 0;
  Buffer.contents buffer

(* The code points of a UTF-8 string. *)
let code_points text =
  let rec go index acc =
    if index >= String.length text then List.rev acc
    else
      let decoded = String.get_utf_8_uchar text index in
      go (index + Uchar.utf_decode_length decoded) (Uchar.to_int (Uchar.utf_decode_uchar decoded) :: acc)
  in
  go 0 []

(* Compatibility ideographs look like others but have code points of their own. *)
let is_compatibility code = (code >= 0xF900 && code <= 0xFAFF) || (code >= 0x2F800 && code <= 0x2FA1F)

(* in_gb2312 is the third column of the source: 0 for a character of GB 2312, the character
   set of Simplified Chinese, and 1 for traditional and rare ones. *)
type entry = { word : string; frequency : float; in_gb2312 : bool; spelling : string }

let read_dictionary path =
  utf8_of_utf16le (read_file path)
  |> String.split_on_char '\n'
  |> List.filter_map (fun line ->
         match String.split_on_char ' ' (String.trim line) with
         | word :: frequency :: flag :: (_ :: _ as syllables) ->
             Some { word; frequency = float_of_string frequency; in_gb2312 = flag = "0"; spelling = String.concat "" syllables }
         | _ -> None)

(* A glyph as a cell of booleans, from the BDF fields of one character. *)
let place_glyph width_and_height rows =
  let pixels = Array.make_matrix cell cell false in
  let w, h, x_offset, y_offset = width_and_height in
  List.iteri
    (fun row hex ->
      let bits = int_of_string ("0x" ^ hex) in
      let total = 4 * String.length hex in
      for column = 0 to w - 1 do
        let x = x_offset + column and y = ascent - (y_offset + h) + row in
        if bits land (1 lsl (total - 1 - column)) <> 0 && x >= 0 && x < cell && y >= 0 && y < cell then
          pixels.(y).(x) <- true
      done)
    rows;
  pixels

(* The glyphs of a BDF font that are two cells wide, by code point. *)
let read_bdf path =
  let glyphs = Hashtbl.create 40000 in
  let code = ref (-1) and width = ref 0 and box = ref (0, 0, 0, 0) and rows = ref [] and in_bitmap = ref false in
  String.split_on_char '\n' (read_file path)
  |> List.iter (fun line ->
         match String.split_on_char ' ' (String.trim line) with
         | [ "ENCODING"; value ] -> code := int_of_string value
         | [ "DWIDTH"; value; _ ] -> width := int_of_string value
         | [ "BBX"; w; h; x; y ] -> box := (int_of_string w, int_of_string h, int_of_string x, int_of_string y)
         | [ "BITMAP" ] ->
             in_bitmap := true;
             rows := []
         | [ "ENDCHAR" ] ->
             in_bitmap := false;
             if !width = cell then Hashtbl.replace glyphs !code (place_glyph !box (List.rev !rows))
         | [ hex ] when !in_bitmap -> rows := hex :: !rows
         | _ -> ());
  glyphs

let weight frequency = max 0 (min 9 (int_of_float (Float.log10 frequency *. 1.4)))

(* The lines of words.txt: spellings in byte order, words by weight. *)
let dictionary_lines entries =
  let by_spelling = Hashtbl.create 30000 in
  List.iter
    (fun entry ->
      let known = Option.value (Hashtbl.find_opt by_spelling entry.spelling) ~default:[] in
      match List.find_opt (fun other -> other.word = entry.word) known with
      | Some other when other.frequency >= entry.frequency -> ()
      | _ -> Hashtbl.replace by_spelling entry.spelling (entry :: List.filter (fun other -> other.word <> entry.word) known))
    entries;
  Hashtbl.fold (fun spelling words acc -> (spelling, words) :: acc) by_spelling []
  |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  |> List.map (fun (spelling, words) ->
         let sorted = List.stable_sort (fun a b -> Float.compare b.frequency a.frequency) words in
         spelling ^ " " ^ String.concat "" (List.map (fun e -> e.word ^ string_of_int (weight e.frequency)) sorted))

let font_bytes glyphs codes =
  let buffer = Buffer.create (List.length codes * 21 + 10) in
  Buffer.add_string buffer "QH1";
  List.iter (fun byte -> Buffer.add_uint8 buffer byte) [ cell; cell; ascent ];
  Buffer.add_uint16_le buffer (List.length codes);
  List.iter
    (fun code ->
      Buffer.add_uint8 buffer (code land 0xFF);
      Buffer.add_uint8 buffer ((code lsr 8) land 0xFF);
      Buffer.add_uint8 buffer (code lsr 16))
    codes;
  List.iter
    (fun code ->
      let pixels = Hashtbl.find glyphs code in
      let byte = ref 0 and count = ref 0 in
      Array.iter
        (Array.iter (fun on ->
             byte := (!byte lsl 1) lor if on then 1 else 0;
             incr count;
             if !count = 8 then begin
               Buffer.add_uint8 buffer !byte;
               byte := 0;
               count := 0
             end))
        pixels;
      if !count > 0 then Buffer.add_uint8 buffer (!byte lsl (8 - !count)))
    codes;
  Buffer.contents buffer

let write_file path contents = Out_channel.with_open_bin path (fun channel -> Out_channel.output_string channel contents)

let () =
  match Sys.argv with
  | [| _; dictionary_path; bdf_path; assets |] ->
      let entries = read_dictionary dictionary_path in
      let glyphs = read_bdf bdf_path in
      let drawable code = Hashtbl.mem glyphs code && not (is_compatibility code) in
      let characters = Hashtbl.create 8000 in
      List.iter
        (fun entry ->
          match code_points entry.word with
          | [ code ] when entry.in_gb2312 && drawable code -> Hashtbl.replace characters code ()
          | _ -> ())
        entries;
      let kept =
        List.filter
          (fun entry ->
            let codes = code_points entry.word in
            let count = List.length codes in
            count >= 1 && count <= 4
            && List.for_all (Hashtbl.mem characters) codes
            && if count = 1 then entry.in_gb2312 else entry.frequency >= word_minimum)
          entries
      in
      let lines = dictionary_lines kept in
      write_file (Filename.concat assets "pinyin/words.txt") (String.concat "\n" lines ^ "\n");
      List.iter (fun code -> if drawable code then Hashtbl.replace characters code ()) (code_points punctuation);
      let codes = List.sort compare (Hashtbl.fold (fun code () acc -> code :: acc) characters []) in
      write_file (Filename.concat assets "fonts/qubix-han-12.font") (font_bytes glyphs codes);
      Printf.printf "%d spellings, %d words, %d glyphs\n" (List.length lines) (List.length kept) (List.length codes)
  | _ ->
      prerr_endline "usage: ocaml scripts/pinyin.ml rawdict_utf16_65105_freq.txt fusion-pixel-12px-monospaced-zh_hans.bdf kit/assets";
      exit 2
