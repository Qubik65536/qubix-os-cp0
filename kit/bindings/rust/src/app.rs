//! What an app is made of above the C interface, as the kit has it in Zig: the action a key
//! asks for, key bindings and the hints they give, the screen a view returns, controls, forms,
//! a question with named answers, screens that open from a menu, and app!, which registers
//! the root of the app with the kit.
//!
//! ```ignore
//! #[derive(Default)]
//! struct Counter { count: i32 }
//!
//! impl Page for Counter {
//!     fn handle_key(&mut self, key: &Key) -> Action { ... }
//!     fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
//!         Screen::new("Parts", b.textf(format_args!("{}", self.count))).hints(KEYS.hints())
//!     }
//! }
//!
//! qubix::app!(Counter);
//! ```
//!
//! The kit calls the root on one thread, one call at a time. A root must not call back into
//! the kit's callbacks while it handles one.

use std::fmt;

use crate::{
    key, text_width, Canvas, Context, Element, Field, FieldOutcome, HeldKeys, Key, ListEvent, ListState, RawCanvas,
    RawHint, RawString, Status, TabsState, Ui, MAX_HINTS,
};

#[repr(C)]
pub(crate) struct RawRange {
    pub(crate) value: i32,
    pub(crate) min: i32,
    pub(crate) max: i32,
    pub(crate) disabled: bool,
}

#[repr(C)]
pub(crate) struct RawScreen {
    pub(crate) title: RawString,
    pub(crate) title_keep: u32,
    pub(crate) title_suffix: RawString,
    pub(crate) body: i32,
    pub(crate) edge_to_edge: bool,
    pub(crate) hints: *const RawHint,
    pub(crate) hint_count: usize,
    pub(crate) pages: u32,
    pub(crate) page: u32,
    pub(crate) focus: i32,
    pub(crate) modal: i32,
    pub(crate) modal_hints: *const RawHint,
    pub(crate) modal_hint_count: usize,
    pub(crate) notification: RawString,
    pub(crate) sheet_over: i32,
    pub(crate) sheet_content: i32,
    pub(crate) popover_beside: i32,
    pub(crate) popover_content: i32,
    pub(crate) status: *const Status,
}

extern "C" {
    fn qubix_ui_screen(screen: *const RawScreen);
    fn qubix_ui_keep(text: *const u8, length: usize, kept: *mut usize) -> *const u8;
    fn qubix_ui_dialog_box(
        message: *const u8,
        length: usize,
        answers: *const RawString,
        count: usize,
        focus: *const TabsState,
        disabled: i32,
    ) -> i32;
    fn qubix_ui_slider_value(range: *const RawRange) -> i32;
    fn qubix_ui_stepper(range: *const RawRange) -> i32;
    fn qubix_ui_choice(labels: *const RawString, count: usize, chosen: u32, disabled: bool) -> i32;
    fn qubix_ui_input_with(
        field: i32,
        prompt: *const u8,
        length: usize,
        active: bool,
        invalid: bool,
        read_only: bool,
    ) -> i32;
    fn qubix_ui_form_field(
        label: *const u8,
        length: usize,
        label_width: i32,
        control: i32,
        focused: bool,
        invalid: bool,
    ) -> i32;
    fn qubix_ui_toggle_switch(on: bool, label: *const u8, length: usize, disabled: bool) -> i32;
    fn qubix_ui_checkbox(label: *const u8, length: usize, checked: bool, mixed: bool, disabled: bool) -> i32;
}

/// What a key asks for. Screens and apps return the same actions: a parent handles Back by
/// returning to its previous screen, and at the root Back and Quit end the app. Zig calls Stay
/// .none; Rust keeps None for Option.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Stay,
    /// Leaves this screen.
    Back,
    /// Ends the whole app, from any screen.
    Quit,
}

/// The key of a binding: a direction is its letter, F, X, Z or C, or the arrow that Fn gives
/// with it. Where letters type, as in a text field, use the arrow alone: Named(key::UP).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trigger {
    Up,
    Down,
    Left,
    Right,
    Named(u32),
    Character(u8),
}

/// Characters as text of one byte each, so a badge for a letter needs no room of its own.
static ASCII: [u8; 128] = {
    let mut all = [0u8; 128];
    let mut index = 0;
    while index < 128 {
        all[index] = (index as u8).to_ascii_uppercase();
        index += 1;
    }
    all
};

impl Trigger {
    pub const ENTER: Trigger = Trigger::Named(key::ENTER);
    pub const ESC: Trigger = Trigger::Named(key::ESC);
    pub const TAB: Trigger = Trigger::Named(key::TAB);
    pub const SPACE: Trigger = Trigger::Named(key::SPACE);

    fn letter(self) -> Option<u8> {
        match self {
            Trigger::Up => Some(b'f'),
            Trigger::Down => Some(b'x'),
            Trigger::Left => Some(b'z'),
            Trigger::Right => Some(b'c'),
            _ => None,
        }
    }

    /// The arrow of a direction; other keys stay.
    fn arrow(self) -> Trigger {
        match self {
            Trigger::Up => Trigger::Named(key::UP),
            Trigger::Down => Trigger::Named(key::DOWN),
            Trigger::Left => Trigger::Named(key::LEFT),
            Trigger::Right => Trigger::Named(key::RIGHT),
            other => other,
        }
    }

    pub fn matches(self, key: &Key) -> bool {
        match (self, self.letter()) {
            (_, Some(letter)) => key.character() == Some(letter as char) || key.named == self.arrow().named(),
            (Trigger::Named(named), None) => key.named == named,
            (Trigger::Character(character), None) => key.character() == Some(character as char),
            _ => false,
        }
    }

    fn named(self) -> u32 {
        match self {
            Trigger::Named(named) => named,
            _ => key::CHARACTER,
        }
    }

    /// The key as the hint bar names it, such as "Ent" or "Fn+L".
    pub fn badge(self) -> &'static str {
        let one = |character: u8| {
            let at = usize::from(character.min(127));
            std::str::from_utf8(&ASCII[at..at + 1]).unwrap_or("?")
        };
        match self {
            Trigger::Character(character) if character >= 128 => "?",
            Trigger::Character(character) => one(character),
            Trigger::Named(named) => match named {
                key::ENTER => "Ent",
                key::SPACE => "Spc",
                key::BACKSPACE => "Bksp",
                key::DELETE => "Del",
                key::INSERT => "Ins",
                key::UP => "Fn+F",
                key::DOWN => "Fn+X",
                key::LEFT => "Fn+Z",
                key::RIGHT => "Fn+C",
                key::PGUP => "Fn+L",
                key::PGDN => "Fn+M",
                key::ESC => "Esc",
                key::TAB => "Tab",
                key::HOME => "Home",
                key::END => "End",
                key::HELP => "Help",
                key::MUTE => "Mute",
                key::QUIETER => "Quieter",
                key::LOUDER => "Louder",
                key::DARKER => "Darker",
                key::BRIGHTER => "Brighter",
                key::SCREENSHOT => "Screenshot",
                key::PLAY => "Play",
                key::PREVIOUS => "Previous",
                key::NEXT => "Next",
                key::F1 => "F1",
                key::F2 => "F2",
                key::F3 => "F3",
                key::F4 => "F4",
                key::F5 => "F5",
                key::F6 => "F6",
                key::F7 => "F7",
                key::F8 => "F8",
                key::F9 => "F9",
                key::F10 => "F10",
                key::F11 => "F11",
                key::F12 => "F12",
                other => key::name(other),
            },
            direction => one(direction.letter().unwrap_or(b'?')),
        }
    }
}

/// A key, the action it stands for and the hint that names it, in one place.
#[derive(Clone, Copy, Debug)]
pub struct Binding<A> {
    pub action: A,
    pub key: Trigger,
    /// What the hint bar says. Empty: the key works, and no hint names it.
    pub label: &'static str,
    /// Held, it acts again with each repeat, as moving does. Otherwise only a fresh press acts,
    /// so a held Enter opens one thing.
    pub repeats: bool,
}

impl<A> Binding<A> {
    /// A key that acts once for each press, such as Enter to open or Esc to go back.
    pub const fn press(action: A, key: Trigger, label: &'static str) -> Self {
        Binding { action, key, label, repeats: false }
    }

    /// A key that acts again while it is held, such as a direction.
    pub const fn repeatable(action: A, key: Trigger, label: &'static str) -> Self {
        Binding { action, key, label, repeats: true }
    }

    /// Whether the key acts: going down without Ctrl, Alt, Shift, Sym or Fn, and a repeat only
    /// for a key that repeats. A release never acts.
    pub fn matches(&self, key: &Key) -> bool {
        if !key.down || (key.repeat && !self.repeats) {
            return false;
        }
        if key.ctrl || key.alt || key.shift || key.sym || key.function {
            return false;
        }
        self.key.matches(key)
    }
}

/// The keys a hint names: text of the app's own, one key, or two in one badge, such as "F/X".
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HintKeys<'a> {
    Text(&'a str),
    One(Trigger),
    Two(Trigger, Trigger),
}

/// A badge made of two keys, kept with the hint.
pub struct Badge {
    bytes: [u8; 24],
    length: usize,
}

impl std::ops::Deref for Badge {
    type Target = str;

    fn deref(&self) -> &str {
        std::str::from_utf8(&self.bytes[..self.length]).unwrap_or("")
    }
}

impl HintKeys<'_> {
    /// The badge: two keys share what their names start with, so Page Up and Page Down give
    /// "Fn+L/M".
    pub fn badge(&self) -> Badge {
        let text = match *self {
            HintKeys::Text(text) => text.to_string(),
            HintKeys::One(key) => key.badge().to_string(),
            HintKeys::Two(first, second) => {
                let (first, second) = (first.badge(), second.badge());
                let common = first.bytes().zip(second.bytes()).take_while(|(a, b)| a == b).count();
                let shared = first[..common].rfind('+').map_or(0, |plus| plus + 1);
                format!("{first}/{}", &second[shared..])
            }
        };
        let mut badge = Badge { bytes: [0; 24], length: 0 };
        let mut cut = text.len().min(badge.bytes.len());
        while !text.is_char_boundary(cut) {
            cut -= 1;
        }
        badge.bytes[..cut].copy_from_slice(&text.as_bytes()[..cut]);
        badge.length = cut;
        badge
    }
}

/// A hint of the bar: the keys it names, and what they do.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct HintItem<'a> {
    pub keys: HintKeys<'a>,
    pub action: &'a str,
}

/// The hints of a screen, in the order the bar shows them: a value that can be kept, combined
/// and returned from a view.
#[derive(Clone, Copy, Debug, Default)]
pub struct Hints<'a> {
    items: [Option<HintItem<'a>>; MAX_HINTS],
    len: usize,
}

impl<'a> Hints<'a> {
    pub fn push(&mut self, item: HintItem<'a>) {
        if self.len == MAX_HINTS {
            return unsafe { crate::qubix_limit_reached(crate::header::LIMIT_HINTS as u32, MAX_HINTS) };
        }
        self.items[self.len] = Some(item);
        self.len += 1;
    }

    /// Hints written by hand, as the kit took them before bindings.
    pub fn of(written: &[crate::Hint<'a>]) -> Self {
        let mut hints = Hints::default();
        for hint in written {
            hints.push(HintItem { keys: HintKeys::Text(hint.key), action: hint.action });
        }
        hints
    }

    /// These hints and one more, written by hand.
    pub fn with(mut self, key: &'a str, action: &'a str) -> Self {
        self.push(HintItem { keys: HintKeys::Text(key), action });
        self
    }

    /// These hints, then those of another part, such as a control's and then the screen's.
    pub fn concat(mut self, other: Hints<'a>) -> Self {
        for item in other.iter() {
            self.push(item);
        }
        self
    }

    pub fn iter(&self) -> impl Iterator<Item = HintItem<'a>> + '_ {
        self.items[..self.len].iter().flatten().copied()
    }

    pub fn len(&self) -> usize {
        self.len
    }

    pub fn is_empty(&self) -> bool {
        self.len == 0
    }

    /// Each hint as the C interface takes it. The badges must outlive the call that takes them.
    fn raw(&self, badges: &[Badge]) -> Vec<RawHint> {
        self.iter()
            .zip(badges)
            .map(|(item, badge)| RawHint {
                key: badge.as_ptr(),
                key_length: badge.len(),
                action: item.action.as_ptr(),
                action_length: item.action.len(),
            })
            .collect()
    }

    fn badges(&self) -> Vec<Badge> {
        self.iter().map(|item| item.keys.badge()).collect()
    }
}

/// The bindings of a screen, in order: match_key gives the action of the first one a key acts
/// on, and hints names them for the hint bar, so a hint can't name a key that does something
/// else. A remap changes the key and its hint together; a new label or a group, such as
/// "F/X Select" for two directions, changes only what the bar shows.
#[derive(Clone, Copy, Debug)]
pub struct Bindings<A, const N: usize> {
    table: [Binding<A>; N],
    /// The binding whose key shares this one's hint, as X shares F's in "F/X Select".
    partner: [Option<usize>; N],
}

impl<A: Copy + PartialEq, const N: usize> Bindings<A, N> {
    pub const fn new(table: [Binding<A>; N]) -> Self {
        Bindings { table, partner: [None; N] }
    }

    fn index(&self, action: A) -> Option<usize> {
        self.table.iter().position(|binding| binding.action == action)
    }

    pub fn get(&self, action: A) -> Option<&Binding<A>> {
        self.index(action).map(|at| &self.table[at])
    }

    /// The action of the first binding the key acts on.
    pub fn match_key(&self, key: &Key) -> Option<A> {
        self.table.iter().find(|binding| binding.matches(key)).map(|binding| binding.action)
    }

    /// The same bindings, with another key for one action. Its hint names the new key.
    pub fn remap(mut self, action: A, key: Trigger) -> Self {
        if let Some(at) = self.index(action) {
            self.table[at].key = key;
        }
        self
    }

    /// The same bindings, with another hint for one action. The key stays; an empty label hides
    /// the hint.
    pub fn relabel(mut self, action: A, label: &'static str) -> Self {
        if let Some(at) = self.index(action) {
            self.table[at].label = label;
        }
        self
    }

    /// The same bindings, each direction on its arrow alone, for where the letters type.
    pub fn arrows_only(mut self) -> Self {
        for binding in &mut self.table {
            binding.key = binding.key.arrow();
        }
        self
    }

    /// The same bindings, with one hint for two actions, such as "F/X Select".
    pub fn group(mut self, first: A, second: A, label: &'static str) -> Self {
        if let (Some(one), Some(other)) = (self.index(first), self.index(second)) {
            self.table[one].label = label;
            self.partner[one] = Some(other);
        }
        self
    }

    /// A hint for each binding with a label, in order. A group gives one hint.
    pub fn hints(&self) -> Hints<'static> {
        let mut hints = Hints::default();
        for (at, binding) in self.table.iter().enumerate() {
            if binding.label.is_empty() || self.partner.contains(&Some(at)) {
                continue;
            }
            let keys = match self.partner[at] {
                Some(other) => HintKeys::Two(binding.key, self.table[other].key),
                None => HintKeys::One(binding.key),
            };
            hints.push(HintItem { keys, action: binding.label });
        }
        hints
    }
}

/// A question over the screen, which takes the keys while it is open, and its hints, which
/// replace the screen's.
#[derive(Clone, Copy)]
pub struct Modal<'f> {
    pub content: Element<'f>,
    pub hints: Hints<'f>,
}

/// What a view returns: everything on the screen for this frame. The kit lays it out and
/// paints it once the view returns.
#[derive(Default)]
pub struct Screen<'f> {
    title: Option<&'f str>,
    title_keeps_end: bool,
    title_suffix: &'f str,
    body: Option<Element<'f>>,
    edge_to_edge: bool,
    hints: Hints<'f>,
    pages: Option<(u32, u32)>,
    focus: Option<i32>,
    modal: Option<Modal<'f>>,
    notification: Option<&'f str>,
    sheet: Option<(Element<'f>, Element<'f>)>,
    popover: Option<(Element<'f>, Element<'f>)>,
    status: Option<Status>,
}

impl<'f> Screen<'f> {
    /// A screen with a title and a body. Text made in the view comes from b.format.
    pub fn new(title: &'f str, body: Element<'f>) -> Self {
        Screen { title: Some(title), body: Some(body), ..Screen::default() }
    }

    /// A screen without a title bar: the body gets its room.
    pub fn untitled(body: Element<'f>) -> Self {
        Screen { body: Some(body), ..Screen::default() }
    }

    /// How a long title is cut: keeping its end, as for a path, and a suffix that stays whole,
    /// such as the input language.
    pub fn title_fit(mut self, keep_end: bool, suffix: &'f str) -> Self {
        self.title_keeps_end = keep_end;
        self.title_suffix = suffix;
        self
    }

    pub fn hints(mut self, hints: Hints<'f>) -> Self {
        self.hints = hints;
        self
    }

    /// A question over the screen: while it is open its hints replace the screen's.
    pub fn modal(mut self, modal: Option<Modal<'f>>) -> Self {
        self.modal = modal;
        self
    }

    /// The page dots at the right end of the hint bar.
    pub fn pages(mut self, count: u32, current: u32) -> Self {
        self.pages = Some((count, current));
        self
    }

    /// The text field that has the keys: while it spells a word its hints replace the screen's
    /// and its candidates show over the body.
    pub fn focus(mut self, field: &Field) -> Self {
        self.focus = Some(field.id);
        self
    }

    pub fn notification(mut self, message: &'f str) -> Self {
        self.notification = Some(message);
        self
    }

    /// The body fills the whole room between the bars, without the standard margins.
    pub fn edge_to_edge(mut self) -> Self {
        self.edge_to_edge = true;
        self
    }

    /// What the title bar shows on the right, for this screen only.
    pub fn status(mut self, status: Status) -> Self {
        self.status = Some(status);
        self
    }

    pub fn sheet(mut self, over: Element<'f>, content: Element<'f>) -> Self {
        self.sheet = Some((over, content));
        self
    }

    pub fn popover(mut self, beside: Element<'f>, content: Element<'f>) -> Self {
        self.popover = Some((beside, content));
        self
    }
}

/// What a view builds a screen with: the frame's Ui. It makes elements and reads the theme and
/// the status; what is on the screen is what the view returns.
pub type Builder<'f> = Ui<'f>;

fn optional(text: Option<&str>) -> RawString {
    text.map_or(RawString { text: std::ptr::null(), length: 0 }, RawString::of)
}

/// How a form shows a control of each kind.
fn raw_range(state: &RangeState) -> RawRange {
    RawRange { value: state.value, min: state.min, max: state.max, disabled: state.disabled }
}

/// The look of a text field: whether it has the keys, was found wrong, or can only be read.
#[derive(Clone, Copy, Default)]
pub struct InputLook {
    pub inactive: bool,
    pub invalid: bool,
    pub read_only: bool,
}

impl<'f> Ui<'f> {
    /// A copy of text that lasts until the frame ends, for a title or a hint made in the view.
    /// Empty when the frame has no room.
    pub fn keep(&self, text: &str) -> &'f str {
        let mut length = 0;
        let kept = unsafe { qubix_ui_keep(text.as_ptr(), text.len(), &mut length) };
        if kept.is_null() {
            return "";
        }
        // The kit copied whole UTF-8 text into the frame, which lasts as long as 'f.
        std::str::from_utf8(unsafe { std::slice::from_raw_parts(kept, length) }).unwrap_or("")
    }

    /// Formatted text that lasts until the frame ends, such as a title with a count.
    pub fn format(&self, arguments: fmt::Arguments) -> &'f str {
        self.keep(&self.print(arguments))
    }

    /// Hints copied into the frame, so that they may come from state that the view borrows.
    pub fn keep_hints(&self, hints: &Hints) -> Hints<'f> {
        let mut kept = Hints::default();
        for item in hints.iter() {
            let keys = match item.keys {
                HintKeys::Text(text) => HintKeys::Text(self.keep(text)),
                HintKeys::One(key) => HintKeys::One(key),
                HintKeys::Two(first, second) => HintKeys::Two(first, second),
            };
            kept.push(HintItem { keys, action: self.keep(item.action) });
        }
        kept
    }

    /// A question for the screen's modal, as b.dialog(question) is in Zig: its box, with the selected answer filled, and the
    /// hints of the keys that answer it.
    pub fn question(&self, question: &Confirmation) -> Modal<'f> {
        let order = question.answers();
        let labels = [RawString::of(question.label(order[0])), RawString::of(question.label(order[1]))];
        let focus = TabsState { selected: question.selected_index() as u32, ..TabsState::new() };
        let disabled = match (question.confirm_disabled, order[0]) {
            (false, _) => -1,
            (true, Choice::Confirm) => 0,
            (true, Choice::Cancel) => 1,
        };
        let message = &question.message;
        let content = Element::of(unsafe {
            qubix_ui_dialog_box(message.as_ptr(), message.len(), labels.as_ptr(), labels.len(), &focus, disabled)
        });
        Modal { content, hints: self.keep_hints(&question.hints()) }
    }

    /// A slider's track with its number beside it, as a form shows it.
    pub fn slider_value(&self, state: &RangeState) -> Element<'f> {
        Element::of(unsafe { qubix_ui_slider_value(&raw_range(state)) })
    }

    /// The number of a stepper between marks that say which way it can still go.
    pub fn stepper(&self, state: &RangeState) -> Element<'f> {
        Element::of(unsafe { qubix_ui_stepper(&raw_range(state)) })
    }

    /// The options of a choice side by side, the chosen one filled.
    pub fn choice(&self, state: &ChoiceState) -> Element<'f> {
        let labels: Vec<RawString> = state.labels.iter().map(|label| RawString::of(label)).collect();
        Element::of(unsafe { qubix_ui_choice(labels.as_ptr(), labels.len(), state.value as u32, state.disabled) })
    }

    /// A text field that shows no cursor where another has the keys, is framed when wrong, or
    /// can only be read.
    pub fn input_with(&self, field: &Field, prompt: &str, look: InputLook) -> Element<'f> {
        let InputLook { inactive, invalid, read_only } = look;
        Element::of(unsafe {
            qubix_ui_input_with(field.id, prompt.as_ptr(), prompt.len(), !inactive, invalid, read_only)
        })
    }

    /// The rows of a form: each field's label, marked where the focus is, and its control.
    pub fn form<N: Copy + PartialEq>(&self, form: &Form<N>) -> Element<'f> {
        let label_width = form.fields.iter().map(|field| text_width(field.label)).max().unwrap_or(0);
        let rows = self.column().gap(crate::Space::Screen);
        for (at, field) in form.fields.iter().enumerate() {
            let focused = at == form.focus;
            let control = self.control(&field.control, focused, field.invalid);
            let label = field.label;
            rows.child(Element::of(unsafe {
                qubix_ui_form_field(label.as_ptr(), label.len(), label_width, control.id, focused, field.invalid)
            }));
        }
        rows
    }

    fn control(&self, control: &Control, focused: bool, invalid: bool) -> Element<'f> {
        match control {
            Control::Slider(state) => self.slider_value(state),
            Control::Stepper(state) => self.stepper(state),
            Control::Switch(state) => {
                Element::of(unsafe { qubix_ui_toggle_switch(state.value, "".as_ptr(), 0, state.disabled) })
            }
            Control::Checkbox(state) => {
                Element::of(unsafe { qubix_ui_checkbox("".as_ptr(), 0, state.value, false, state.disabled) })
            }
            Control::Choice(state) => self.choice(state),
            Control::Text(field) => {
                self.input_with(field, "", InputLook { inactive: !focused, invalid, read_only: false })
            }
        }
    }

    /// Puts what a view returned on the screen.
    pub fn show(&mut self, screen: Screen<'f>) {
        if let Some(status) = screen.status {
            self.status = status;
        }
        let badges = screen.hints.badges();
        let hints = screen.hints.raw(&badges);
        let modal_hints = screen.modal.map(|modal| modal.hints).unwrap_or_default();
        let modal_badges = modal_hints.badges();
        let modal_raw = modal_hints.raw(&modal_badges);
        let (pages, page) = screen.pages.unwrap_or((0, 0));
        let pair = |layer: Option<(Element, Element)>| layer.map_or((-1, -1), |(one, other)| (one.id, other.id));
        let (sheet_over, sheet_content) = pair(screen.sheet);
        let (popover_beside, popover_content) = pair(screen.popover);
        let raw = RawScreen {
            title: optional(screen.title),
            title_keep: u32::from(screen.title_keeps_end),
            title_suffix: RawString::of(screen.title_suffix),
            body: screen.body.map_or(-1, |body| body.id),
            edge_to_edge: screen.edge_to_edge,
            hints: hints.as_ptr(),
            hint_count: hints.len(),
            pages,
            page,
            focus: screen.focus.unwrap_or(-1),
            modal: screen.modal.map_or(-1, |modal| modal.content.id),
            modal_hints: modal_raw.as_ptr(),
            modal_hint_count: modal_raw.len(),
            notification: optional(screen.notification),
            sheet_over,
            sheet_content,
            popover_beside,
            popover_content,
            status: std::ptr::null(),
        };
        unsafe { qubix_ui_screen(&raw) };
    }
}

/// An answer to a question: the one that does the thing asked about, or the one that leaves it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Choice {
    Confirm,
    Cancel,
}

/// What a key did to an open question.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    Pending,
    Cancelled,
    Confirmed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum QuestionKey {
    Previous,
    Next,
    Choose,
    Cancel,
}

/// A question with two answers, such as "Reset the count?" with Keep and Reset. While it is
/// open it takes every key, so nothing reaches the screen behind it, and it says which answer
/// was given by name, so the meaning stays when the buttons change places. Z and C move, Enter
/// gives the selected answer and Esc cancels. Only a key pressed while it is open counts.
pub struct Confirmation {
    message: String,
    confirm_label: String,
    cancel_label: String,
    confirm_first: bool,
    confirm_disabled: bool,
    pub keys: Bindings<QuestionKey, 4>,
    pub selected: Choice,
    held: HeldKeys,
}

impl Confirmation {
    /// Z/C move, Enter chooses and Esc cancels; Esc's hint names the cancel answer,
    /// such as "Esc Keep".
    pub fn default_keys() -> Bindings<QuestionKey, 4> {
        Bindings::new([
            Binding::repeatable(QuestionKey::Previous, Trigger::Left, ""),
            Binding::repeatable(QuestionKey::Next, Trigger::Right, ""),
            Binding::press(QuestionKey::Choose, Trigger::ENTER, "Choose"),
            Binding::press(QuestionKey::Cancel, Trigger::ESC, ""),
        ])
        .group(QuestionKey::Previous, QuestionKey::Next, "Move")
    }

    /// A question whose cancel answer shows first. Every caller names the answer that starts
    /// selected, so a reader sees what a fresh Enter does.
    pub fn new(
        message: impl Into<String>,
        cancel: impl Into<String>,
        confirm: impl Into<String>,
        starting: Choice,
    ) -> Self {
        Confirmation {
            message: message.into(),
            confirm_label: confirm.into(),
            cancel_label: cancel.into(),
            confirm_first: false,
            confirm_disabled: false,
            keys: Confirmation::default_keys(),
            selected: starting,
            held: HeldKeys::default(),
        }
    }

    /// The confirm answer on the left.
    pub fn confirm_first(mut self) -> Self {
        self.confirm_first = true;
        self
    }

    /// The confirm answer shows but can't be given, such as Apply before every choice is made.
    pub fn confirm_disabled(mut self, disabled: bool) -> Self {
        self.confirm_disabled = disabled;
        self
    }

    /// The answers in the order they show, left to right.
    pub fn answers(&self) -> [Choice; 2] {
        if self.confirm_first {
            [Choice::Confirm, Choice::Cancel]
        } else {
            [Choice::Cancel, Choice::Confirm]
        }
    }

    pub fn label(&self, choice: Choice) -> &str {
        match choice {
            Choice::Confirm => &self.confirm_label,
            Choice::Cancel => &self.cancel_label,
        }
    }

    /// Where the selected answer shows: 0 on the left, 1 on the right.
    pub fn selected_index(&self) -> usize {
        usize::from(self.answers()[0] != self.selected)
    }

    /// Takes every key while the question is open. A key it doesn't use, or one held from
    /// before, keeps the question open and reaches nothing else.
    pub fn handle_key(&mut self, key: &Key) -> Outcome {
        let Some(own) = self.held.filter(key) else {
            return Outcome::Pending;
        };
        match self.keys.match_key(&own) {
            Some(QuestionKey::Previous) => self.selected = self.answers()[0],
            Some(QuestionKey::Next) => self.selected = self.answers()[1],
            Some(QuestionKey::Choose) if self.selected == Choice::Cancel => return Outcome::Cancelled,
            Some(QuestionKey::Choose) if self.confirm_disabled => {}
            Some(QuestionKey::Choose) => return Outcome::Confirmed,
            Some(QuestionKey::Cancel) => return Outcome::Cancelled,
            None => {}
        }
        Outcome::Pending
    }

    /// The hints while the question is open.
    pub fn hints(&self) -> Hints<'_> {
        let mut shown = self.keys;
        // A disabled answer offers no Enter.
        if self.confirm_disabled && self.selected == Choice::Confirm {
            shown = shown.relabel(QuestionKey::Choose, "");
        }
        let mut hints = Hints::default();
        for item in shown.hints().iter() {
            hints.push(item);
        }
        if shown.get(QuestionKey::Cancel).is_some_and(|cancel| cancel.label.is_empty()) {
            let esc = shown.get(QuestionKey::Cancel).map_or(Trigger::ESC, |cancel| cancel.key);
            let mut cut = self.cancel_label.len().min(16);
            while !self.cancel_label.is_char_boundary(cut) {
                cut -= 1;
            }
            hints.push(HintItem { keys: HintKeys::One(esc), action: &self.cancel_label[..cut] });
        }
        hints
    }
}

/// A number between two limits that Z and C move by a step, and that stays at a limit: a
/// slider or a stepper, as kit.SliderState and kit.StepperState in Zig.
#[derive(Clone, Copy, Debug)]
pub struct RangeState {
    pub value: i32,
    pub min: i32,
    pub max: i32,
    pub step: i32,
    /// Shown muted. Its keys are taken and change nothing, and no hint offers them.
    pub disabled: bool,
    pub keys: Bindings<RangeKey, 2>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RangeKey {
    Less,
    More,
}

impl RangeState {
    /// Z or the left arrow for less, C or the right arrow for more. Both repeat while held.
    pub const DEFAULT_KEYS: Bindings<RangeKey, 2> = Bindings::new([
        Binding::repeatable(RangeKey::Less, Trigger::Left, "-"),
        Binding::repeatable(RangeKey::More, Trigger::Right, "+"),
    ]);

    /// A value outside the limits starts at the nearest one.
    pub fn new(min: i32, max: i32, step: i32, value: i32) -> Self {
        RangeState {
            value: value.clamp(min, max),
            min,
            max,
            step: step.max(1),
            disabled: false,
            keys: Self::DEFAULT_KEYS,
        }
    }

    pub fn handle_key(&mut self, key: &Key) -> FieldOutcome {
        let Some(action) = self.keys.match_key(key) else {
            return FieldOutcome::Ignored;
        };
        if self.disabled {
            return FieldOutcome::Used;
        }
        let next = match action {
            RangeKey::Less => self.value.saturating_sub(self.step).max(self.min),
            RangeKey::More => self.value.saturating_add(self.step).min(self.max),
        };
        if next == self.value {
            return FieldOutcome::Used;
        }
        self.value = next;
        FieldOutcome::Changed
    }

    pub fn hints(&self) -> Hints<'static> {
        if self.disabled {
            Hints::default()
        } else {
            self.keys.hints()
        }
    }

    /// How far the value is from the lower limit to the upper one, from 0 to 100.
    pub fn percent(&self) -> u8 {
        if self.max <= self.min {
            return 100;
        }
        ((i64::from(self.value) - i64::from(self.min)) * 100 / (i64::from(self.max) - i64::from(self.min))) as u8
    }
}

/// A setting that is on or off, as a switch or a checkbox. Enter turns it over, once for each
/// press.
#[derive(Clone, Copy, Debug)]
pub struct ToggleState {
    pub value: bool,
    pub disabled: bool,
    pub keys: Bindings<(), 1>,
}

impl ToggleState {
    pub const DEFAULT_KEYS: Bindings<(), 1> = Bindings::new([Binding::press((), Trigger::ENTER, "Toggle")]);

    pub fn new(value: bool) -> Self {
        ToggleState { value, disabled: false, keys: Self::DEFAULT_KEYS }
    }

    pub fn handle_key(&mut self, key: &Key) -> FieldOutcome {
        if self.keys.match_key(key).is_none() {
            return FieldOutcome::Ignored;
        }
        if self.disabled {
            return FieldOutcome::Used;
        }
        self.value = !self.value;
        FieldOutcome::Changed
    }

    pub fn hints(&self) -> Hints<'static> {
        if self.disabled {
            Hints::default()
        } else {
            self.keys.hints()
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChoiceKey {
    Previous,
    Next,
}

/// One of a few options side by side, such as a mode. Z and C choose; past the last comes the
/// first again.
#[derive(Clone, Copy, Debug)]
pub struct ChoiceState {
    pub labels: &'static [&'static str],
    pub value: usize,
    pub wrap: bool,
    pub disabled: bool,
    pub keys: Bindings<ChoiceKey, 2>,
}

impl ChoiceState {
    pub fn default_keys() -> Bindings<ChoiceKey, 2> {
        Bindings::new([
            Binding::repeatable(ChoiceKey::Previous, Trigger::Left, ""),
            Binding::repeatable(ChoiceKey::Next, Trigger::Right, ""),
        ])
        .group(ChoiceKey::Previous, ChoiceKey::Next, "Choose")
    }

    pub fn new(labels: &'static [&'static str]) -> Self {
        ChoiceState { labels, value: 0, wrap: true, disabled: false, keys: Self::default_keys() }
    }

    pub fn handle_key(&mut self, key: &Key) -> FieldOutcome {
        let Some(action) = self.keys.match_key(key) else {
            return FieldOutcome::Ignored;
        };
        let count = self.labels.len();
        if self.disabled || count < 2 {
            return FieldOutcome::Used;
        }
        // The options may be fewer since the last key. It goes on from the one that shows.
        let before = self.value.min(count - 1);
        self.value = match action {
            ChoiceKey::Previous if before > 0 => before - 1,
            ChoiceKey::Previous if self.wrap => count - 1,
            ChoiceKey::Previous => 0,
            ChoiceKey::Next if before + 1 < count => before + 1,
            ChoiceKey::Next if self.wrap => 0,
            ChoiceKey::Next => before,
        };
        if self.value == before {
            FieldOutcome::Used
        } else {
            FieldOutcome::Changed
        }
    }

    pub fn hints(&self) -> Hints<'static> {
        if self.disabled || self.labels.len() < 2 {
            Hints::default()
        } else {
            self.keys.hints()
        }
    }

    /// The name of the chosen option: the last one when there are fewer now, and "" when there are none.
    pub fn label(&self) -> &'static str {
        self.labels.get(self.value).or(self.labels.last()).copied().unwrap_or("")
    }
}

/// The control of a field of a form.
pub enum Control {
    Slider(RangeState),
    Stepper(RangeState),
    Switch(ToggleState),
    Checkbox(ToggleState),
    Choice(ChoiceState),
    Text(Field),
}

impl Control {
    fn handle_key(&mut self, key: &Key) -> FieldOutcome {
        match self {
            Control::Slider(state) | Control::Stepper(state) => state.handle_key(key),
            Control::Switch(state) | Control::Checkbox(state) => state.handle_key(key),
            Control::Choice(state) => state.handle_key(key),
            Control::Text(field) => field.key(*key),
        }
    }

    fn hints(&self) -> Hints<'static> {
        match self {
            Control::Slider(state) | Control::Stepper(state) => state.hints(),
            Control::Switch(state) | Control::Checkbox(state) => state.hints(),
            Control::Choice(state) => state.hints(),
            // A text field has the letters, and its word's hints come with the screen's focus.
            Control::Text(_) => Hints::default(),
        }
    }

    /// The number of a slider or a stepper, the chosen option of a choice, and 1 for a setting
    /// that is on.
    pub fn number(&self) -> i32 {
        match self {
            Control::Slider(state) | Control::Stepper(state) => state.value,
            Control::Switch(state) | Control::Checkbox(state) => i32::from(state.value),
            Control::Choice(state) => state.value as i32,
            Control::Text(_) => 0,
        }
    }

    /// The text of a text field, and "" for the others.
    pub fn text(&self) -> &str {
        match self {
            Control::Text(field) => field.text(),
            _ => "",
        }
    }
}

/// What a key did to a form: nothing for it, a key it took with no change, such as moving the
/// focus, or a change of this field's value.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FormEvent<N> {
    Ignored,
    Used,
    Changed(N),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FormKey {
    Previous,
    Next,
    Tab,
}

pub struct FormField<N> {
    pub name: N,
    pub label: &'static str,
    pub control: Control,
    invalid: bool,
}

/// Fields declared once, each with a name, a label and a control. The form keeps the focus,
/// gives each key to the focused control first, and moves the focus with F/X, or with the
/// arrows where a text field has the letters, and with Tab. A change says which field by name.
pub struct Form<N> {
    fields: Vec<FormField<N>>,
    focus: usize,
    pub keys: Bindings<FormKey, 3>,
}

impl<N: Copy + PartialEq> Form<N> {
    /// F/X or the arrows move to the field above or below and stop at the ends; Tab goes to the
    /// next one, and from the last to the first.
    pub fn default_keys() -> Bindings<FormKey, 3> {
        Bindings::new([
            Binding::repeatable(FormKey::Previous, Trigger::Up, ""),
            Binding::repeatable(FormKey::Next, Trigger::Down, ""),
            Binding::press(FormKey::Tab, Trigger::TAB, ""),
        ])
        .group(FormKey::Previous, FormKey::Next, "Field")
    }

    pub fn new(fields: impl IntoIterator<Item = (N, &'static str, Control)>) -> Self {
        Form {
            fields: fields
                .into_iter()
                .map(|(name, label, control)| FormField { name, label, control, invalid: false })
                .collect(),
            focus: 0,
            keys: Self::default_keys(),
        }
    }

    fn at(&self, name: N) -> usize {
        self.fields.iter().position(|field| field.name == name).unwrap_or(0)
    }

    pub fn control(&self, name: N) -> &Control {
        &self.fields[self.at(name)].control
    }

    pub fn control_mut(&mut self, name: N) -> &mut Control {
        let at = self.at(name);
        &mut self.fields[at].control
    }

    /// The field that has the focus.
    pub fn focus(&self) -> N {
        self.fields[self.focus].name
    }

    /// The text field that has the keys, for the screen's focus.
    pub fn text_focus(&self) -> Option<&Field> {
        match &self.fields.get(self.focus)?.control {
            Control::Text(field) => Some(field),
            _ => None,
        }
    }

    /// Moves the focus. A text field that loses it drops a word half spelled.
    pub fn set_focus(&mut self, name: N) {
        let to = self.at(name);
        if to == self.focus {
            return;
        }
        if let Some(Control::Text(field)) = self.fields.get_mut(self.focus).map(|field| &mut field.control) {
            field.leave();
        }
        self.focus = to;
    }

    /// Marks a field wrong and gives it the focus, as when a check before saving fails.
    pub fn reject(&mut self, name: N) {
        let at = self.at(name);
        self.fields[at].invalid = true;
        self.set_focus(name);
    }

    fn active_keys(&self) -> Bindings<FormKey, 3> {
        if self.text_focus().is_some() {
            self.keys.arrows_only()
        } else {
            self.keys
        }
    }

    /// Gives the key to the focused control, then moves the focus. Every key goes to the
    /// control, releases too, as a text field's input method needs.
    pub fn handle_key(&mut self, key: &Key) -> FormEvent<N> {
        let Some(field) = self.fields.get_mut(self.focus) else {
            return FormEvent::Ignored;
        };
        match field.control.handle_key(key) {
            FieldOutcome::Changed => {
                field.invalid = false;
                return FormEvent::Changed(field.name);
            }
            FieldOutcome::Used => return FormEvent::Used,
            FieldOutcome::Ignored => {}
        }
        if self.fields.len() < 2 {
            return FormEvent::Ignored;
        }
        let last = self.fields.len() - 1;
        let to = match self.active_keys().match_key(key) {
            Some(FormKey::Previous) => self.focus.saturating_sub(1),
            Some(FormKey::Next) => (self.focus + 1).min(last),
            Some(FormKey::Tab) if self.focus == last => 0,
            Some(FormKey::Tab) => self.focus + 1,
            None => return FormEvent::Ignored,
        };
        let name = self.fields[to].name;
        self.set_focus(name);
        FormEvent::Used
    }

    /// The hints of the form's keys, then those of the focused control.
    pub fn hints(&self) -> Hints<'static> {
        let own = if self.fields.len() > 1 { self.active_keys().hints() } else { Hints::default() };
        own.concat(self.fields.get(self.focus).map(|field| field.control.hints()).unwrap_or_default())
    }
}

/// A screen of an app, or the whole app: it handles keys and returns a screen for each frame.
/// One that wants time asks for it with tick_interval.
pub trait Page {
    fn handle_key(&mut self, key: &Key) -> Action;
    fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f>;
    /// Milliseconds until the next tick, or None for no ticks.
    fn tick_interval(&self) -> Option<u32> {
        None
    }
    /// The time since the last tick. It may end the screen, or the app, as when the work it
    /// waited for has ended.
    fn tick(&mut self, _elapsed_ms: u32) -> Action {
        Action::Stay
    }
    /// The app left the front, or came back. Out of the front it draws nothing and gets no keys,
    /// but ticks go on. The release of a key held then goes elsewhere, so a root ends here what
    /// it started. The open page of a MenuApp gets that release first.
    fn focused(&mut self, _on: bool) {}
}

/// A root that draws its frames itself, with the canvas and with frames of the Ui that it
/// opens, as the catalogue does. Register it with render_app!.
pub trait Render {
    fn handle_key(&mut self, key: &Key) -> Action;
    fn render(&mut self, canvas: &mut Canvas, context: &Context);
    fn tick_interval(&self) -> Option<u32> {
        None
    }
    /// As Page::tick.
    fn tick(&mut self, _elapsed_ms: u32) -> Action {
        Action::Stay
    }
    /// As Page::focused.
    fn focused(&mut self, _on: bool) {}
}

/// The rows of a menu that fit between the bars.
const MENU_ROWS: u32 = (crate::header::BODY_HEIGHT / crate::ROW_HEIGHT) as u32;

/// The screens of an app that open from one place, such as a menu, each with its own state for
/// as long as the app runs. One is open at a time: it gets the keys, the frames and the time,
/// and its Back returns to where it was opened from. Work that goes on after a screen closes
/// belongs to the app.
pub struct Navigation {
    pages: Vec<(&'static str, Box<dyn Page>)>,
    current: Option<usize>,
    held: HeldKeys,
}

impl Navigation {
    pub fn new(pages: Vec<(&'static str, Box<dyn Page>)>) -> Self {
        Navigation { pages, current: None, held: HeldKeys::default() }
    }

    pub fn labels(&self) -> Vec<&'static str> {
        self.pages.iter().map(|(label, _)| *label).collect()
    }

    pub fn len(&self) -> usize {
        self.pages.len()
    }

    pub fn is_empty(&self) -> bool {
        self.pages.is_empty()
    }

    /// The open page, or None while the home has the screen.
    pub fn current(&self) -> Option<usize> {
        self.current
    }

    /// Opens a page, and closes the one that is open first, also when it is the same one. A key
    /// that is down now, such as the Enter that opened it, gives it nothing until it is pressed
    /// again.
    pub fn open(&mut self, index: usize) {
        if index < self.pages.len() {
            self.close();
            // Without an open page the keys that are down are the home's.
            self.held.hand_over();
            self.current = Some(index);
        }
    }

    /// Closes the open page. It gets the releases of the keys still down, and keeps its state.
    pub fn close(&mut self) {
        let Some(index) = self.current.take() else {
            return;
        };
        for release in self.held.hand_over() {
            self.pages[index].1.handle_key(&release);
        }
    }

    /// Gives a key to the open page and returns what is left of its action: Back closes the
    /// page. None when no page is open: the key is the home's.
    pub fn handle_key(&mut self, key: &Key) -> Option<Action> {
        let Some(own) = self.held.filter(key) else {
            return Some(Action::Stay);
        };
        let index = self.current?;
        let action = self.pages[index].1.handle_key(&own);
        Some(self.after(action))
    }

    /// Back from the open page closes it; any other action goes on.
    fn after(&mut self, action: Action) -> Action {
        if action != Action::Back {
            return action;
        }
        self.close();
        Action::Stay
    }

    pub fn view<'f>(&self, b: &Builder<'f>) -> Option<Screen<'f>> {
        Some(self.pages[self.current?].1.view(b))
    }

    /// When the open page wants time. A closed page gets none.
    pub fn tick_interval(&self) -> Option<u32> {
        self.pages[self.current?].1.tick_interval()
    }

    /// Gives the time to the open page. Its Back closes it, as a key's does.
    pub fn tick(&mut self, elapsed_ms: u32) -> Action {
        let Some(index) = self.current else {
            return Action::Stay;
        };
        let action = self.pages[index].1.tick(elapsed_ms);
        self.after(action)
    }

    /// The app has left the front, or is back. The open page first gets the releases of the keys
    /// still down, as those come up elsewhere, and then hears it.
    pub fn focused(&mut self, on: bool) {
        let releases = self.held.hand_over();
        self.held.forget();
        let Some(index) = self.current else {
            return;
        };
        let page = &mut self.pages[index].1;
        for release in releases {
            page.handle_key(&release);
        }
        page.focused(on);
    }
}

/// An app that is a menu of pages: F/X choose one, Enter opens it, and its Back returns to the
/// same row. Esc on the menu goes back, which at the root ends the app.
pub struct MenuApp {
    title: &'static str,
    pub navigation: Navigation,
    menu: ListState,
}

impl MenuApp {
    pub fn new(title: &'static str, pages: Vec<(&'static str, Box<dyn Page>)>) -> Self {
        MenuApp { title, navigation: Navigation::new(pages), menu: ListState { rows: MENU_ROWS, ..ListState::new() } }
    }

    /// The row the menu has selected.
    pub fn selected(&self) -> usize {
        self.menu.selected as usize
    }
}

impl Page for MenuApp {
    fn handle_key(&mut self, key: &Key) -> Action {
        if let Some(action) = self.navigation.handle_key(key) {
            return action;
        }
        match self.menu.handle_key(key, self.navigation.len()) {
            Some(ListEvent::Confirm(index)) => self.navigation.open(index),
            Some(ListEvent::Cancel) => return Action::Back,
            _ => {}
        }
        Action::Stay
    }

    fn tick_interval(&self) -> Option<u32> {
        self.navigation.tick_interval()
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.navigation.tick(elapsed_ms)
    }

    fn focused(&mut self, on: bool) {
        self.navigation.focused(on);
    }

    fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
        if let Some(screen) = self.navigation.view(b) {
            return screen;
        }
        let count = self.navigation.len();
        let mut hints = Hints::default();
        if count > 1 {
            hints.push(HintItem { keys: HintKeys::Two(Trigger::Up, Trigger::Down), action: "select" });
        }
        if count > 0 {
            hints.push(HintItem { keys: HintKeys::One(Trigger::ENTER), action: "open" });
        }
        hints.push(HintItem { keys: HintKeys::One(Trigger::ESC), action: "quit" });
        let options = crate::ListOptions { scroll_bar: true, ..crate::ListOptions::default() };
        Screen::new(self.title, b.list(&self.menu, &self.navigation.labels(), options)).hints(hints)
    }
}

/// What the root's key callback returns to the kit: true ends the app.
pub fn quits(action: Action) -> bool {
    matches!(action, Action::Back | Action::Quit)
}

/// The root's tick interval as the kit takes it: -1 for none.
pub fn interval(milliseconds: Option<u32>) -> i32 {
    milliseconds.map_or(-1, |ms| i32::try_from(ms).unwrap_or(i32::MAX))
}

/// Draws a frame of a page: the kit's plain background, then the screen its view returns.
///
/// # Safety
///
/// canvas and context are those the kit gives qubix_app_render, valid for this call.
pub unsafe fn render_page<P: Page>(page: &mut P, canvas: *mut RawCanvas, context: *const Context) {
    let context = unsafe { &*context };
    let mut canvas = Canvas::new(canvas);
    canvas.clear(context.theme().background);
    Ui::frame(&mut canvas, context, |ui| {
        let screen = page.view(ui);
        ui.show(screen);
    });
}

/// Draws a frame of a root that renders itself.
///
/// # Safety
///
/// As for render_page.
pub unsafe fn render_root<R: Render>(root: &mut R, canvas: *mut RawCanvas, context: *const Context) {
    let context = unsafe { &*context };
    root.render(&mut Canvas::new(canvas), context);
}

/// Registers the root of the app, a Page with a Default value, with the kit: it exports the
/// six functions the kit calls, keeps the root between them, and turns Back or Quit at the
/// root into the end of the app. The kit then drops the root, also when the device asks the app to end, so its Drop
/// ends the threads and the programs that it started. Use it once, at the app's entry point, never in a screen
/// that another app may open.
///
/// ```ignore
/// qubix::app!(Counter);
/// ```
#[macro_export]
macro_rules! app {
    ($root:ty) => {
        $crate::__register!($root, $crate::Page, $crate::render_page);
    };
}

/// Registers a root that draws its frames itself, a Render with a Default value, as app! does.
#[macro_export]
macro_rules! render_app {
    ($root:ty) => {
        $crate::__register!($root, $crate::Render, $crate::render_root);
    };
}

#[doc(hidden)]
#[macro_export]
macro_rules! __register {
    ($root:ty, $role:path, $render:path) => {
        thread_local! {
            /// The root until the app ends.
            static QUBIX_ROOT: ::std::cell::RefCell<::std::option::Option<$root>> =
                ::std::cell::RefCell::new(::std::option::Option::Some(<$root as ::std::default::Default>::default()));
        }

        #[no_mangle]
        pub extern "C" fn qubix_app_start() {
            extern "C" fn end() {
                // Not while it is borrowed: a Drop may take its time.
                let root = QUBIX_ROOT.with_borrow_mut(::std::option::Option::take);
                ::std::mem::drop(root);
            }
            QUBIX_ROOT.with(|_| {});
            $crate::at_end(end);
        }

        #[no_mangle]
        pub extern "C" fn qubix_app_handle_key(key: $crate::Key) -> bool {
            QUBIX_ROOT.with_borrow_mut(|root| {
                root.as_mut().is_some_and(|root| $crate::quits(<$root as $role>::handle_key(root, &key)))
            })
        }

        /// # Safety
        ///
        /// The kit passes a canvas and a context that stay valid for this call.
        #[no_mangle]
        pub unsafe extern "C" fn qubix_app_render(canvas: *mut $crate::RawCanvas, context: *const $crate::Context) {
            QUBIX_ROOT.with_borrow_mut(|root| {
                if let ::std::option::Option::Some(root) = root {
                    unsafe { $render(root, canvas, context) }
                }
            });
        }

        #[no_mangle]
        pub extern "C" fn qubix_app_tick_interval() -> i32 {
            QUBIX_ROOT.with_borrow(|root| {
                $crate::interval(root.as_ref().and_then(|root| <$root as $role>::tick_interval(root)))
            })
        }

        #[no_mangle]
        pub extern "C" fn qubix_app_tick(elapsed_ms: u32) -> bool {
            QUBIX_ROOT.with_borrow_mut(|root| {
                root.as_mut().is_some_and(|root| $crate::quits(<$root as $role>::tick(root, elapsed_ms)))
            })
        }

        #[no_mangle]
        pub extern "C" fn qubix_app_focused(on: bool) {
            QUBIX_ROOT.with_borrow_mut(|root| {
                if let ::std::option::Option::Some(root) = root {
                    <$root as $role>::focused(root, on);
                }
            });
        }
    };
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stand_ins::{built, context, THEME};

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    enum Command {
        Less,
        More,
        Reset,
        Leave,
    }

    const KEYS: Bindings<Command, 4> = Bindings::new([
        Binding::repeatable(Command::Less, Trigger::Left, "-"),
        Binding::repeatable(Command::More, Trigger::Right, "+"),
        Binding::press(Command::Reset, Trigger::ENTER, "Reset"),
        Binding::press(Command::Leave, Trigger::ESC, "Back"),
    ]);

    fn badges(hints: &Hints) -> Vec<String> {
        hints.iter().map(|item| format!("{} {}", &*item.keys.badge(), item.action)).collect()
    }

    #[test]
    fn a_binding_acts_on_a_fresh_press_and_a_repeat_only_when_it_repeats() {
        let enter = Key::named(key::ENTER);
        assert_eq!(KEYS.match_key(&enter), Some(Command::Reset));
        assert_eq!(KEYS.match_key(&Key { repeat: true, ..enter }), None);
        assert_eq!(KEYS.match_key(&Key { repeat: true, ..Key::typed('c') }), Some(Command::More));
        assert_eq!(KEYS.match_key(&Key { named: key::RIGHT, ..enter }), Some(Command::More));
        assert_eq!(KEYS.match_key(&Key { ctrl: true, ..Key::typed('c') }), None);
        assert_eq!(KEYS.match_key(&Key { down: false, ..Key::typed('c') }), None);
    }

    #[test]
    fn hints_follow_a_remap_a_new_label_and_a_group() {
        assert_eq!(badges(&KEYS.hints()), ["Z -", "C +", "Ent Reset", "Esc Back"]);
        let moved = KEYS.remap(Command::Reset, Trigger::SPACE).relabel(Command::Leave, "Quit");
        assert_eq!(moved.match_key(&Key::named(key::SPACE)), Some(Command::Reset));
        assert_eq!(badges(&moved.hints()), ["Z -", "C +", "Spc Reset", "Esc Quit"]);
        let grouped = KEYS.group(Command::Less, Command::More, "Count");
        assert_eq!(badges(&grouped.hints()), ["Z/C Count", "Ent Reset", "Esc Back"]);
        let pages = Bindings::new([
            Binding::press(Command::Less, Trigger::Named(key::PGUP), ""),
            Binding::press(Command::More, Trigger::Named(key::PGDN), ""),
        ])
        .group(Command::Less, Command::More, "Page");
        assert_eq!(badges(&pages.hints()), ["Fn+L/M Page"]);
        assert_eq!(badges(&KEYS.arrows_only().hints())[0], "Fn+Z -");
    }

    #[test]
    fn a_question_starts_on_the_answer_named_and_takes_every_key() {
        let mut question = Confirmation::new("Reset the count?", "Keep", "Reset", Choice::Cancel);
        let enter = Key::named(key::ENTER);
        assert_eq!(question.handle_key(&Key { repeat: true, ..enter }), Outcome::Pending);
        assert_eq!(question.handle_key(&Key::typed('c')), Outcome::Pending);
        assert_eq!(question.selected, Choice::Confirm);
        assert_eq!(question.handle_key(&Key { ctrl: true, ..Key::typed('q') }), Outcome::Pending);
        assert_eq!(badges(&question.hints()), ["Z/C Move", "Ent Choose", "Esc Keep"]);
        assert_eq!(question.handle_key(&enter), Outcome::Confirmed);
        let mut kept = Confirmation::new("Reset the count?", "Keep", "Reset", Choice::Cancel);
        assert_eq!(kept.handle_key(&enter), Outcome::Cancelled);
        let mut esc = Confirmation::new("Apply?", "Review", "Apply", Choice::Confirm).confirm_disabled(true);
        assert_eq!(esc.handle_key(&enter), Outcome::Pending);
        assert_eq!(badges(&esc.hints()), ["Z/C Move", "Esc Review"]);
        assert_eq!(esc.handle_key(&Key::named(key::ESC)), Outcome::Cancelled);
    }

    #[test]
    fn controls_stay_in_their_limits_and_say_what_changed() {
        let mut volume = RangeState::new(0, 100, 10, 95);
        assert_eq!(volume.handle_key(&Key::typed('c')), FieldOutcome::Changed);
        assert_eq!(volume.value, 100);
        assert_eq!(volume.handle_key(&Key::typed('c')), FieldOutcome::Used);
        assert_eq!(volume.handle_key(&Key::named(key::ESC)), FieldOutcome::Ignored);
        volume.disabled = true;
        assert_eq!(volume.handle_key(&Key::typed('z')), FieldOutcome::Used);
        assert!(volume.hints().is_empty());
        let mut wifi = ToggleState::new(false);
        assert_eq!(wifi.handle_key(&Key::named(key::ENTER)), FieldOutcome::Changed);
        assert_eq!(wifi.handle_key(&Key { repeat: true, ..Key::named(key::ENTER) }), FieldOutcome::Ignored);
        assert!(wifi.value);
        let mut mode = ChoiceState::new(&["Type", "Mouse", "Media"]);
        assert_eq!(mode.handle_key(&Key::typed('z')), FieldOutcome::Changed);
        assert_eq!(mode.label(), "Media");
        assert_eq!(badges(&mode.hints()), ["Z/C Choose"]);
    }

    #[test]
    fn a_choice_whose_options_get_fewer_goes_on_from_the_one_that_shows() {
        const ALL: &[&str] = &["A", "B", "C", "D", "E"];
        for wrap in [true, false] {
            let mut mode = ChoiceState { value: 4, wrap, ..ChoiceState::new(&ALL[..2]) };
            assert_eq!(mode.label(), "B");
            assert_eq!(mode.handle_key(&Key::typed('z')), FieldOutcome::Changed);
            assert_eq!(mode.label(), "A");
            mode.value = 4;
            let (outcome, value) = if wrap { (FieldOutcome::Changed, 0) } else { (FieldOutcome::Used, 1) };
            assert_eq!((mode.handle_key(&Key::typed('c')), mode.value), (outcome, value));
            for (count, label) in [(1, "A"), (0, "")] {
                mode.value = 4;
                mode.labels = &ALL[..count];
                assert_eq!((mode.label(), mode.handle_key(&Key::typed('c'))), (label, FieldOutcome::Used));
            }
            mode.labels = ALL;
            assert_eq!(mode.label(), "E");
            mode.labels = &ALL[..2];
            mode.disabled = true;
            assert_eq!((mode.handle_key(&Key::typed('z')), mode.label()), (FieldOutcome::Used, "B"));
        }
    }

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    enum Setting {
        Volume,
        Brightness,
    }

    fn settings() -> Form<Setting> {
        Form::new([
            (Setting::Volume, "Volume", Control::Slider(RangeState::new(0, 100, 10, 70))),
            (Setting::Brightness, "Brightness", Control::Slider(RangeState::new(0, 100, 5, 40))),
        ])
    }

    #[test]
    fn a_form_moves_the_focus_and_names_the_field_that_changed() {
        let mut form = settings();
        assert_eq!(form.handle_key(&Key::typed('c')), FormEvent::Changed(Setting::Volume));
        assert_eq!(form.handle_key(&Key::typed('x')), FormEvent::Used);
        assert_eq!(form.handle_key(&Key::typed('c')), FormEvent::Changed(Setting::Brightness));
        assert_eq!((form.control(Setting::Volume).number(), form.control(Setting::Brightness).number()), (80, 45));
        assert_eq!(form.handle_key(&Key::typed('x')), FormEvent::Used);
        assert_eq!(form.focus(), Setting::Brightness);
        assert_eq!(form.handle_key(&Key::named(key::TAB)), FormEvent::Used);
        assert_eq!(form.focus(), Setting::Volume);
        assert_eq!(form.handle_key(&Key::named(key::ESC)), FormEvent::Ignored);
        assert_eq!(badges(&form.hints()), ["F/X Field", "Z -", "C +"]);
        let mut other = settings();
        other.reject(Setting::Brightness);
        assert_eq!((other.focus(), form.control(Setting::Volume).number()), (Setting::Brightness, 80));
    }

    #[derive(Default)]
    pub(super) struct Counter {
        count: i32,
        question: Option<Confirmation>,
    }

    impl Page for Counter {
        fn handle_key(&mut self, key: &Key) -> Action {
            if let Some(question) = &mut self.question {
                match question.handle_key(key) {
                    Outcome::Pending => return Action::Stay,
                    Outcome::Confirmed => self.count = 0,
                    Outcome::Cancelled => {}
                }
                self.question = None;
                return Action::Stay;
            }
            match KEYS.match_key(key) {
                Some(Command::Less) => self.count -= 1,
                Some(Command::More) => self.count += 1,
                Some(Command::Reset) => {
                    self.question = Some(Confirmation::new("Reset?", "Keep", "Reset", Choice::Cancel))
                }
                Some(Command::Leave) => return Action::Back,
                None => {}
            }
            Action::Stay
        }

        fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
            Screen::new(b.format(format_args!("Count {}", self.count)), b.text("parts"))
                .hints(KEYS.hints())
                .modal(self.question.as_ref().map(|question| b.question(question)))
        }
    }

    #[test]
    fn a_menu_keeps_two_counters_apart_and_back_returns_to_it() {
        let mut tools = MenuApp::new(
            "Tools",
            vec![("Counter", Box::new(Counter::default())), ("Counter 2", Box::new(Counter::default()))],
        );
        let enter = Key::named(key::ENTER);
        let esc = Key::named(key::ESC);
        for key in [enter, Key::typed('c'), Key { repeat: true, ..Key::typed('c') }, esc] {
            assert_eq!(tools.handle_key(&key), Action::Stay);
        }
        for key in [Key::typed('x'), enter, Key::typed('z')] {
            tools.handle_key(&key);
        }
        assert_eq!(tools.navigation.current(), Some(1));
        let mut canvas = Canvas::new(std::ptr::null_mut());
        let shown = context(&THEME);
        Ui::frame(&mut canvas, &shown, |ui| {
            let screen = tools.view(ui);
            ui.show(screen);
        });
        assert!(built(|frame| frame.calls.contains(&"title Count -1".to_string())));
        assert_eq!(tools.handle_key(&esc), Action::Stay);
        assert_eq!(tools.selected(), 1);
        tools.handle_key(&Key::typed('f'));
        tools.handle_key(&enter);
        Ui::frame(&mut canvas, &shown, |ui| {
            let screen = tools.view(ui);
            ui.show(screen);
        });
        assert!(built(|frame| frame.calls.contains(&"title Count 2".to_string())));
        tools.handle_key(&esc);
        assert_eq!(tools.handle_key(&esc), Action::Back);
        assert!(quits(Action::Back) && quits(Action::Quit) && !quits(Action::Stay));
        assert_eq!((interval(None), interval(Some(100)), interval(Some(u32::MAX))), (-1, 100, i32::MAX));
    }

    /// A screen that sounds while Space is down, and writes down what it hears.
    struct Tone(std::rc::Rc<std::cell::RefCell<Vec<&'static str>>>);

    impl Page for Tone {
        fn handle_key(&mut self, key: &Key) -> Action {
            if key.named == key::SPACE {
                self.0.borrow_mut().push(if key.down { "on" } else { "off" });
            }
            Action::Stay
        }

        fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
            Screen::new("Tone", b.text("Hold Space."))
        }

        fn focused(&mut self, on: bool) {
            self.0.borrow_mut().push(if on { "front" } else { "left" });
        }
    }

    #[test]
    fn a_menu_tells_its_open_page_that_the_app_left_the_front() {
        let heard = std::rc::Rc::new(std::cell::RefCell::new(Vec::new()));
        let mut tools = MenuApp::new("Tools", vec![("Tone", Box::new(Tone(heard.clone())))]);
        // A closed page hears nothing.
        tools.focused(false);
        tools.focused(true);
        tools.handle_key(&Key::named(key::ENTER));
        tools.handle_key(&Key::named(key::SPACE));
        tools.focused(false);
        tools.focused(true);
        assert_eq!(*heard.borrow(), ["on", "off", "left", "front"]);
    }

    #[test]
    fn a_page_opened_over_another_gives_it_its_releases_and_gets_no_key_that_is_down() {
        let space = Key::named(key::SPACE);
        // The other page, and the open one again.
        for next in [1, 0] {
            let heard = [(); 2].map(|()| std::rc::Rc::new(std::cell::RefCell::new(Vec::new())));
            let mut pages = Navigation::new(vec![
                ("Tone", Box::new(Tone(heard[0].clone())) as Box<dyn Page>),
                ("Tone 2", Box::new(Tone(heard[1].clone()))),
            ]);
            pages.open(0);
            pages.handle_key(&space);
            pages.open(next);
            assert_eq!(pages.current(), Some(next));
            assert_eq!(*heard[0].borrow(), ["on", "off"]);
            pages.handle_key(&Key { repeat: true, ..space });
            pages.handle_key(&Key { down: false, ..space });
            pages.close();
            assert_eq!(*heard[0].borrow(), ["on", "off"]);
            assert!(heard[1].borrow().is_empty());
            pages.open(next);
            pages.handle_key(&space);
            assert_eq!(heard[next].borrow().last(), Some(&"on"));
        }
    }

    #[test]
    fn a_screen_shows_its_title_hints_and_question_through_the_kit() {
        let mut counter = Counter::default();
        counter.handle_key(&Key::named(key::ENTER));
        let mut canvas = Canvas::new(std::ptr::null_mut());
        Ui::frame(&mut canvas, &context(&THEME), |ui| {
            let screen = counter.view(ui);
            ui.show(screen);
        });
        let calls = built(|frame| frame.calls.clone());
        assert!(calls.contains(&"title Count 0".to_string()));
        assert!(calls.contains(&"hint Esc Keep".to_string()));
        assert!(!calls.contains(&"hint Ent Reset".to_string()));
        assert!(calls.contains(&"modal Reset? Keep,Reset".to_string()));
    }
}

/// The registration of a root, as an app's lib.rs has it, and the six functions it exports.
#[cfg(test)]
mod registration {
    use super::tests::Counter;
    use super::{Action, Builder, Page, Screen};
    use crate::stand_ins::{context, THEME};
    use crate::{key, Key};

    /// Counter with a timer that Space starts and that ends the app when it runs out. It
    /// waits while the app is out of the front.
    #[derive(Default)]
    struct Timed {
        counter: Counter,
        left_ms: u32,
        away: bool,
        /// Something that the app holds until its end.
        held: std::rc::Rc<()>,
    }

    impl Page for Timed {
        fn handle_key(&mut self, key: &Key) -> Action {
            if key.down && key.is(key::SPACE) {
                self.left_ms = 300;
                return Action::Stay;
            }
            self.counter.handle_key(key)
        }

        fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
            self.counter.view(b)
        }

        fn tick_interval(&self) -> Option<u32> {
            (self.left_ms > 0 && !self.away).then_some(100)
        }

        fn tick(&mut self, elapsed_ms: u32) -> Action {
            self.left_ms = self.left_ms.saturating_sub(elapsed_ms);
            if self.left_ms == 0 {
                Action::Quit
            } else {
                Action::Stay
            }
        }

        fn focused(&mut self, on: bool) {
            self.away = !on;
        }
    }

    crate::app!(Timed);

    #[test]
    fn the_root_keeps_its_state_between_calls_and_back_ends_the_app() {
        qubix_app_start();
        assert!(!qubix_app_handle_key(Key::typed('c')));
        assert!(!qubix_app_handle_key(Key::typed('c')));
        assert_eq!(qubix_app_tick_interval(), -1);
        unsafe { qubix_app_render(std::ptr::null_mut(), &context(&THEME)) };
        assert!(crate::stand_ins::built(|frame| frame.calls.contains(&"title Count 2".to_string())));
        assert!(qubix_app_handle_key(Key::named(key::ESC)));
    }

    #[test]
    fn the_root_hears_when_the_app_leaves_the_front_and_a_tick_can_end_it() {
        qubix_app_start();
        assert!(!qubix_app_handle_key(Key::named(key::SPACE)));
        assert_eq!(qubix_app_tick_interval(), 100);
        qubix_app_focused(false);
        assert_eq!(qubix_app_tick_interval(), -1);
        qubix_app_focused(true);
        assert!(!qubix_app_tick(100));
        assert!(qubix_app_tick(200));
    }

    #[test]
    fn the_root_is_dropped_when_the_app_ends_and_not_made_again() {
        qubix_app_start();
        let held = QUBIX_ROOT.with_borrow(|root| std::rc::Rc::downgrade(&root.as_ref().unwrap().held));
        assert!(held.upgrade().is_some());
        assert!(crate::stand_ins::end_app(), "the kit was told of the end");
        assert!(held.upgrade().is_none());
        // Whatever comes now finds nobody.
        qubix_app_focused(false);
        assert!(!qubix_app_handle_key(Key::named(key::ESC)));
        assert_eq!(qubix_app_tick_interval(), -1);
        assert!(QUBIX_ROOT.with_borrow(Option::is_none));
    }
}
