// Check the catalogue page in the browser: the index, its links, search, every entry and its
// guide, a reset, a state picked in a guide, time, device events, both themes, the launcher, and
// who has the keys.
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
  for (const name of ['width', 'height']) check(kitFile(name) === 'kit/canvas.zig', 'the source of ' + name)
  check(kitFile('tickInterval') === 'kit/app.zig' && kitFile('widthOf') === 'kit/kit.zig', 'the sources of other names')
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

  // Keys that repeat redraw between two ticks. The demo gets as much time with them as without.
  const heldFor = (demo, start, repeat) => {
    const real = { now: performance.now, setTimeout, clearTimeout, appSend }
    const given = []
    let now = 0
    let due = null
    try {
      performance.now = () => now
      window.clearTimeout = () => (due = null)
      window.setTimeout = (run, wait) => (due = { run, at: now + wait })
      appSend = (line) => {
        if (line.startsWith('tick ')) given.push(Number(line.slice(5)))
        real.appSend(line)
      }
      open(named(demo))
      z.appReset(named(demo))
      press(start)
      for (let key = repeat; now < 1000; now += 5) {
        if (now >= key) {
          deliver('key repeat up')
          draw()
          key += repeat
        }
        if (due && now >= due.at) {
          const { run } = due
          due = null
          run()
        }
      }
      return given
    } finally {
      Object.assign(window, { setTimeout: real.setTimeout, clearTimeout: real.clearTimeout, appSend: real.appSend })
      delete performance.now
      ticked = null
      draw()
    }
  }
  for (const [demo, start] of [
    ['Stopwatch', 'space'],
    ['Spinner', 'enter'],
  ]) {
    const alone = heldFor(demo, start, Infinity)
    const held = heldFor(demo, start, 30)
    const sum = (times) => times.reduce((total, time) => total + time, 0)
    check(alone.length > 5 && alone.join() === held.join(), demo + ' gets its ticks while a key repeats: ' + held.join() + ', not ' + alone.join())
    check(sum(held) >= 800 && sum(held) <= 1000, demo + ' gets all the time that passed')
  }
  open(named('Battery'))
  const full = frame()
  deliver('battery 15')
  draw()
  check(!same(frame(), full), 'the battery event shows')
  deliver('battery 82')

  // The button, the text beside the screen and the screen change together, in both directions.
  const panel = () => [$('live').getAttribute('aria-pressed'), $('status').textContent, $('reset').textContent].join(' / ')
  open(slider)
  $('live').click()
  check(liveView && z.view() === 0, 'the live launcher shows Home')
  check(panel() === 'true / Home as the Device Starts It / Reset Launcher', 'the panel of the launcher')
  check(!document.querySelector('[data-id][aria-current=true]'), 'no demo is marked beside the launcher')
  document.querySelector('[data-id="' + slider + '"]').click()
  check(!liveView && panel() === 'false / Slider / Reset Demo', 'a demo ends the launcher')
  $('live').click()
  $('live').click()
  check(!liveView && panel() === 'false / Slider / Reset Demo', 'the button leads back to the demo')

  // Keys belong to the screen only while it has the focus.
  const key = (target, type, name, more = {}) =>
    target.dispatchEvent(new KeyboardEvent(type, { key: name, code: name, bubbles: true, cancelable: true, ...more }))
  z.appReset(slider)
  draw()
  const still = frame()
  check(document.activeElement === screenCanvas, 'opening a demo gives the screen the keys')
  for (const target of [document.body, $('live'), $('lookup')]) check(key(target, 'keydown', 'c'), 'the page keeps its keys')
  check(same(frame(), still), 'keys outside the screen change nothing in it')
  check(!key(screenCanvas, 'keydown', 'c') && !same(frame(), still), 'the screen takes its keys')
  check(!key(screenCanvas, 'keydown', 'Tab'), 'Tab is a key of the device')
  check(down.size === 2, 'two keys are down')
  check(key(screenCanvas, 'keydown', 'Tab', { shiftKey: true }), 'Shift+Tab leaves the screen')
  key(screenCanvas, 'keydown', 'F6', { shiftKey: true })
  check(document.activeElement === $('lookup') && down.size === 0, 'Shift+F6 leads to the search, and the held keys come up')
  $('lookup').value = 'Rating'
  key($('lookup'), 'keydown', 'Enter')
  check(showing().index === named('Rating') && document.activeElement === screenCanvas, 'Enter in the search opens a demo')
  $('lookup').value = ''
  // As from the keyboard: the focus stays on the button.
  $('theme').focus()
  $('theme').click()
  $('theme').click()
  check(document.activeElement === $('theme'), 'a button used from the keyboard keeps the focus')
  focusScreen()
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
