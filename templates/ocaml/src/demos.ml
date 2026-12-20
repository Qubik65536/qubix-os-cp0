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
    (* Input *)
    Text_entry.demo;
    Key_events.demo;
    Modifiers.demo;
    Hold_key.demo;
    (* Drawing *)
    Shapes.demo;
    Blending.demo;
    Clipping.demo;
    Rgb565.demo;
    Hit_test.demo;
    Frame_size.demo;
    (* Style *)
    Palette.demo;
    Icons.demo;
    Fonts.demo;
    Wallpaper.demo;
    Alignment.demo;
    Theme_files.demo;
    (* Runtime *)
    Motion.demo;
    Date_math.demo;
    Battery.demo;
    Caps.demo;
    Device_status.demo;
    App_lifecycle.demo;
    (* Recipes *)
    Parts_counter.demo;
    Stopwatch.demo;
    Arithmetic.demo;
    Search.demo;
    Form.demo;
    Event_log.demo;
    (* Actions *)
    Button.demo;
    Checkbox.demo;
    Switch.demo;
    Clipboard.demo;
    Rating.demo;
    Toolbar.demo;
    (* Fields *)
    Slider.demo;
    Number_input.demo;
    Radio.demo;
    Select.demo;
    Time_field.demo;
    Colour_picker.demo;
    Date_picker.demo;
    (* Navigation *)
    Tabs.demo;
    Menu.demo;
    Accordion.demo;
    Command.demo;
    Steps.demo;
    Scroll_view.demo;
    (* Feedback *)
    Alert.demo;
    Progress.demo;
    Spinner.demo;
    Notification.demo;
    Badge.demo;
    Skeleton.demo;
    Message.demo;
    (* Views *)
    Dialog.demo;
    Sheet.demo;
    Popover.demo;
    Image.demo;
    Editor.demo;
    Split_view.demo;
    (* Data *)
    Table.demo;
    Tree.demo;
    Chart.demo;
    Virtual_list.demo;
    Diff.demo;
    Description_list.demo;
  ]
