// The panel beside the screen: what the entry in front is, the public names it uses, its keys,
// what to check, and its sources; and the list of all entries with the catalogue's search.
const repository = 'https://github.com/Qubik65536/qubix-os-cp0/blob/main/'
const languages = { zig: 0, cpp: 1, rust: 2, ocaml: 3 }

// Where the kit defines a public name, for the link to its implementation.
const kitFiles = [
  [/^ui\.|^Ui\b/, 'kit/ui/ui.zig'],
  [/^(ListState|TabsState)/, 'kit/ui/keys.zig'],
  [/^(SliderState|StepperState|SwitchState|CheckboxState|ChoiceState)/, 'kit/ui/controls.zig'],
  [/^(TableColumn)/, 'kit/ui/table.zig'],
  [/^(Justify|Align)/, 'kit/ui/element.zig'],
  [/^TextField/, 'kit/text_field.zig'],
  [/^(KeyEvent|NamedKey)/, 'kit/event.zig'],
  [/^(Canvas|Color|Rect|(width|height)$)/, 'kit/canvas.zig'],
  [/^(Theme|BuiltInTheme|Role)/, 'kit/theme.zig'],
  [/^Date/, 'kit/date.zig'],
  [/^(draw|PageIndicator|Hint$)/, 'kit/widgets.zig'],
  [/^Icon/, 'kit/icon.zig'],
  [/^(mono|small|clock|Font)$/, 'kit/font.zig'],
  [/^wallpaper/, 'kit/wallpaper.zig'],
  [/^(Context|run|handleKey|view|tick|tickInterval)/, 'kit/app.zig'],
]

function kitFile(name) {
  const found = kitFiles.find(([pattern]) => pattern.test(name))
  return found ? found[1] : 'kit/kit.zig'
}

function link(text, path) {
  const anchor = document.createElement('a')
  anchor.href = repository + path
  anchor.target = '_blank'
  anchor.rel = 'noopener'
  anchor.textContent = text
  return anchor
}

function paragraph(label, text) {
  const line = document.createElement('p')
  const strong = document.createElement('strong')
  strong.textContent = label + ' '
  line.append(strong, text)
  return line
}

let shown = null

// Shows the entry in front, what the catalogue's own screens do, or the launcher. Only a change
// redraws it.
function follow(again = false) {
  const { index, guide } = showing()
  const key = liveView ? 'live' : index + (guide ? 'g' : '')
  if (key === shown && !again) return
  shown = key
  const about = $('about')
  about.replaceChildren()
  $('live').setAttribute('aria-pressed', String(liveView))
  $('reset').textContent = liveView ? 'Reset Launcher' : 'Reset Demo'
  for (const button of document.querySelectorAll('[data-id]'))
    button.setAttribute('aria-current', String(!liveView && Number(button.dataset.id) === index))
  if (liveView) {
    $('badge').textContent = 'ZIG LAUNCHER'
    $('status').textContent = 'Home as the Device Starts It'
    about.append(paragraph('Keys', 'F/X/Z/C move, Enter opens, Space searches, Esc goes back. Device events come from the buttons below.'))
    return
  }
  if (index < 0) {
    $('badge').textContent = 'ZIG CATALOGUE'
    $('status').textContent = 'The Catalogue App'
    about.append(
      paragraph('Keys', 'F/X/Z/C or the arrows pick a category, Enter opens it, Space searches every name.'),
      paragraph('Then', 'Enter tries a demo. F1, for Fn+H, opens its guide. Esc goes back.'),
    )
    return
  }
  const entry = entries[index]
  $('badge').textContent = entry.kindLabel.toUpperCase() + ' · ' + entry.category.toUpperCase()
  $('status').textContent = entry.name + (guide ? ' · Guide' : '')
  about.append(paragraph('Use', entry.use), paragraph('Keys', entry.keys), paragraph('Check', entry.result))
  if (entry.states.length)
    about.append(paragraph('States', entry.states.join(', ') + '. Pick one in the guide (F1) with Z/C.'))
  if (entry.api.length) {
    const names = paragraph('Public Names', '')
    entry.api.forEach((name, at) => {
      if (at) names.append(', ')
      names.append(link(name, kitFile(name)))
    })
    about.append(names)
  }
  if (entry.kind === 'recipe') about.append(paragraph('To Reuse It', 'Copy the example file: the kit has no single call for it.'))
  if (entry.kind === 'simulation') about.append(paragraph('Note', 'The effect is pretend on the device too.'))
  const sources = paragraph('Example', '')
  const chosen = languages[$('language').value]
  sources.append(link(entry.paths[chosen].replace(/^templates\/\w+\//, ''), entry.paths[chosen]))
  sources.append(' · In ')
  Object.entries(languages).forEach(([language, at], count) => {
    if (count) sources.append(', ')
    sources.append(link(language, entry.paths[at]))
  })
  const stable = document.createElement('a')
  stable.href = '#' + entry.slug
  stable.textContent = '#' + entry.slug
  about.append(sources, paragraph('Link', stable))
}

// The entries by category, as on the two pages of the catalogue, with the search above them.
function build() {
  const page = (first) => {
    const grid = first ? $('library') : $('controls')
    grid.replaceChildren()
    for (const category of categories.slice(first ? 0 : 6, first ? 6 : 12)) {
      const column = document.createElement('div')
      const title = document.createElement('strong')
      title.textContent = category
      column.append(title)
      for (const entry of entries.filter((each) => each.category === category)) {
        const button = document.createElement('button')
        button.textContent = entry.name
        button.dataset.id = entry.index
        button.title = entry.kindLabel
        button.onclick = () => {
          open(entry.index)
          focusScreen()
        }
        column.append(button)
      }
      grid.append(column)
    }
  }
  page(true)
  page(false)
  $('lookup').oninput = () => {
    const query = $('lookup').value
    const found = new Set(find(query))
    for (const button of document.querySelectorAll('[data-id]')) button.hidden = !found.has(Number(button.dataset.id))
    $('result').textContent = found.size + ' Found'
  }
  $('lookup').onkeydown = (event) => {
    if (event.key !== 'Enter') return
    const [first] = find($('lookup').value)
    if (first === undefined) return
    open(first)
    // This Enter belongs to the search.
    event.preventDefault()
    focusScreen()
  }
  // Device events that the emulator's panel sends, here as buttons.
  const device = [
    ['Battery 15%', 'battery 15'],
    ['Battery 82%', 'battery 82'],
    ['Charging', 'charging on'],
    ['On Battery', 'charging off'],
    ['No Wi-Fi', 'wifi 0'],
    ['Wi-Fi 3', 'wifi 3'],
    ['LoRa Cap', 'cap lora'],
    ['No Cap', 'cap none'],
  ]
  const keys = [
    ['Fn+H (F1)', 'help'],
    ['Ctrl+Space', 'ctrl+space'],
    ['Esc', 'esc'],
    ['Enter', 'enter'],
    ['Tab', 'tab'],
  ]
  $('keys').replaceChildren()
  for (const [label, name] of keys) {
    const button = document.createElement('button')
    button.textContent = label
    button.onclick = (event) => {
      press(name)
      afterClick(event)
    }
    $('keys').append(button)
  }
  for (const [label, line] of device) {
    const button = document.createElement('button')
    button.textContent = label
    button.onclick = (event) => {
      deliver(line)
      draw()
      afterClick(event)
    }
    $('keys').append(button)
  }
}
