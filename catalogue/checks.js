// Check the catalogue page in the browser: the index, its links, search, every entry and its
// guide, a reset, a state picked in a guide, time, device events, both themes and the launcher.
function runChecks() {
  const check = (value, label) => {
    if (!value) throw Error(label)
  }
  const frame = () => new Uint32Array(ctx.getImageData(0, 0, 320 * zoom, 170 * zoom).data.buffer).slice()
  const same = (a, b) => a.length === b.length && a.every((value, at) => value === b[at])
  const named = (name) => entries.find((entry) => entry.name === name).index
  const typeText = (text) => [...text].forEach((character) => press(character === ' ' ? 'space' : character))
  let routes = 0
  const blank = new Uint32Array(320 * zoom * 170 * zoom)
  z.appStart()
  draw()
  check(!same(frame(), blank) && new Set(frame()).size > 2, 'the grid draws in colour')

  check(entries.length === 72, '72 entries')
  check(new Set(entries.map((entry) => entry.name)).size === 72, 'unique names')
  check(new Set(entries.map((entry) => entry.slug)).size === 72, 'unique links')
  for (const entry of entries) {
    check(['component', 'helper', 'recipe', 'simulation'].includes(entry.kind) && entry.kindLabel, 'kind of ' + entry.name)
    check(entry.use && entry.keys && entry.result, 'guide of ' + entry.name)
    check(!['component', 'helper'].includes(entry.kind) || entry.api.length > 0, 'public names of ' + entry.name)
    check(entry.paths.length === 4 && entry.paths.every((path) => path.includes('/src/demos/')), 'sources of ' + entry.name)
  }
  check(entries[named('List')].paths[3].endsWith('/list_screen.ml'), "OCaml's List is list_screen.ml")

  for (const [query, name] of [
    ['ListState', 'List'],
    ['kit.ListState', 'List'],
    ['list_state', 'List'],
    ['listWindow', 'Virtual List'],
    ['list_window', 'Virtual List'],
    ['drawTile', 'Tiles'],
    ['confirmation', 'Dialog'],
    ['focus trap', 'Dialog'],
    ['Choices', 'Radio'],
    ['Toggle', 'Button'],
  ]) {
    const [first] = find(query)
    check(first !== undefined && entries[first].name === name, 'search ' + query)
    $('lookup').value = query
    $('lookup').oninput()
    const visible = [...document.querySelectorAll('[data-id]')].filter((button) => !button.hidden).length
    check(visible === find(query).length, 'the list follows the search ' + query)
  }
  $('lookup').value = ''
  $('lookup').oninput()

  for (let theme = 0; theme < 2; theme++) {
    for (const entry of entries) {
      open(entry.index)
      check(showing().index === entry.index && !showing().guide, 'open ' + entry.name)
      check($('status').textContent === entry.name && location.hash === '#' + entry.slug, 'panel of ' + entry.name)
      check($('about').textContent.includes(entry.keys), 'keys of ' + entry.name)
      press('help')
      check(showing().guide, 'guide of ' + entry.name)
      press('help')
      check(!showing().guide, 'back from the guide of ' + entry.name)
      routes++
    }
    $('theme').click()
  }

  // The keys of the device reach the same demo as a link does.
  z.appStart()
  press('enter')
  press('x')
  press('enter')
  check(showing().index === named('Key Hints'), 'Enter, X, Enter opens Key Hints')
  press('esc')
  press('esc')
  check(showing().index === -1, 'Esc goes back to the grid')
  press('space')
  typeText('drawTile')
  press('enter')
  check(showing().index === named('Tiles'), 'search opens Tiles')
  routes += 2

  // A reset gives the same first frame, and a state picked in the guide shows in the demo.
  const slider = named('Slider')
  open(slider)
  z.appReset(slider)
  draw()
  const start = frame()
  press('c')
  check(!same(frame(), start), 'C moves the slider')
  $('reset').click()
  check(same(frame(), start), 'reset gives the first frame again')
  press('help')
  press('c')
  press('help')
  check(!same(frame(), start), 'the guide picks Fine')
  $('reset').click()

  // Time comes only while a demo asks for it, and device events reach the next frame.
  open(named('Stopwatch'))
  check(z.appInterval() === -1, 'a stopped stopwatch asks for no time')
  press('space')
  check(z.appInterval() === 100, 'a running one asks every 100 ms')
  const before = frame()
  appSend('tick 1000')
  draw()
  check(!same(frame(), before), 'a tick moves the time')
  press('space')
  open(named('Battery'))
  const full = frame()
  deliver('battery 15')
  draw()
  check(!same(frame(), full), 'the battery event shows')
  deliver('battery 82')

  $('live').click()
  check(liveView && z.view() === 0, 'the live launcher shows Home')
  $('live').click()
  z.appStart()
  history.replaceState(null, '', location.pathname + location.search)
  draw()
  return 'PASS ' + routes + ' routes through 72 entries in both themes'
}
if (new URLSearchParams(location.search).has('test')) {
  const result = $('resultChecks')
  try {
    document.title = runChecks()
  } catch (e) {
    document.title = 'FAIL ' + e.message
    console.error(e)
  }
  result.hidden = false
  result.textContent = document.title
  document.body.prepend(result)
}
