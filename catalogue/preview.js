// Run the Zig template's catalogue in the browser, demos and all, and keep the page in step. The
// screen gets keys only while it has the focus, so the page itself works from a keyboard too.
const screenCanvas = $('screen').querySelector('canvas')
ctx = screenCanvas.getContext('2d')
let zoom = 4
let liveView = false
let timer = null
// When the open demo last got time, and which demo it was. It is null while no time runs.
let ticked = null
let timed = -1
// The kit's name of each key that is down, by the browser's code, so its release matches.
const down = new Map()

const decoder = new TextDecoder()
function inputText(length) {
  return decoder.decode(new Uint8Array(z.memory.buffer, z.input(), length))
}

// The index of demos, as the Zig template has it.
const entries = Array.from({ length: z.entryCount() }, (_, index) => {
  const [name, category, kind, kindLabel, api, terms, use, keys, result, sources, states] =
    inputText(z.entryInfo(index)).split('\n')
  const list = (line) => (line ? line.split('\t') : [])
  const paths = list(sources)
  return {
    index,
    name,
    category,
    kind,
    kindLabel,
    api: list(api),
    terms: list(terms),
    use,
    keys,
    result,
    paths,
    slug: paths[0].split('/').pop().replace('.zig', ''),
    states: list(states),
  }
})
const categories = [...new Set(entries.map((entry) => entry.category))]

// The demos that the catalogue's own search finds, best first.
function find(query) {
  const count = z.appSearch(sendBuf(query))
  return Array.from(new Uint8Array(z.memory.buffer, z.input(), count))
}

function showing() {
  const value = z.appShowing()
  return value < 0 ? { index: -1, guide: false } : { index: value % 1000, guide: value >= 1000 }
}

// Puts the keys on the screen.
function focusScreen() {
  screenCanvas.focus({ preventScroll: true })
}

// After a click with the mouse the screen has the keys again. From the keyboard the focus stays
// on the button.
function afterClick(event) {
  if (event.detail > 0) focusScreen()
}

function draw() {
  if (liveView) {
    clearTimeout(timer)
    ticked = null
    ctx.putImageData(raster(0, 0, [], zoom), 0, 0)
    follow()
    return
  }
  ctx.putImageData(image(z.appPaint(zoom), zoom), 0, 0)
  schedule()
  follow()
}

// Time goes to the catalogue only while it asks for it, as the runtime gives it. A frame between two
// ticks, as for a key that repeats, leaves the next one due when it was.
function schedule() {
  clearTimeout(timer)
  const interval = z.appInterval()
  const { index } = showing()
  const now = performance.now()
  if (interval < 0) ticked = null
  else if (ticked === null || index !== timed) ticked = now
  timed = index
  if (ticked === null) return
  timer = setTimeout(() => {
    const at = performance.now()
    appSend('tick ' + Math.max(1, Math.round(at - ticked)))
    ticked = at
    draw()
  }, Math.max(0, interval - (now - ticked)))
}

function appSend(line) {
  z.appEvent(sendBuf(line))
}

function deliver(line) {
  if (liveView) send(line)
  else appSend(line)
}

function press(name) {
  deliver('key down ' + name)
  deliver('key up ' + name)
  draw()
}

// The kit's name for a browser key. Arrows stand in for Fn with F, X, Z and C, and F1 for
// Fn+H, which the browser keeps for itself.
function keyName(event) {
  const named = {
    ' ': 'space',
    Enter: 'enter',
    Escape: 'esc',
    Backspace: 'backspace',
    Tab: 'tab',
    Delete: 'delete',
    Home: 'home',
    End: 'end',
    PageUp: 'pgup',
    PageDown: 'pgdn',
    ArrowUp: 'up',
    ArrowDown: 'down',
    ArrowLeft: 'left',
    ArrowRight: 'right',
    F1: 'help',
  }[event.key]
  const base = named || (/^[!-~]$/.test(event.key) ? (event.ctrlKey ? event.key.toLowerCase() : event.key) : null)
  if (!base) return null
  return (event.ctrlKey ? 'ctrl+' : '') + base
}

screenCanvas.addEventListener('keydown', (event) => {
  if (event.metaKey || event.altKey) return
  // Tab is a key of the device, so two others leave the screen: Shift+Tab goes back as in any page,
  // and Shift+F6 goes on to the search below.
  if (event.key === 'Tab' && event.shiftKey) return
  if (event.key === 'F6' && event.shiftKey) {
    event.preventDefault()
    $('lookup').focus()
    return
  }
  const name = keyName(event)
  if (!name) return
  event.preventDefault()
  if (!event.repeat) down.set(event.code, name)
  deliver((event.repeat ? 'key repeat ' : 'key down ') + name)
  draw()
})
document.addEventListener('keyup', (event) => {
  const name = down.get(event.code)
  if (!name) return
  down.delete(event.code)
  deliver('key up ' + name)
  draw()
})
// A key that is down comes up elsewhere.
screenCanvas.addEventListener('blur', () => {
  if (!down.size) return
  for (const name of down.values()) deliver('key up ' + name)
  down.clear()
  draw()
})

function open(index) {
  liveView = false
  ticked = null
  z.appOpen(index)
  history.replaceState(null, '', '#' + entries[index].slug)
  draw()
}

function resize() {
  screenCanvas.width = 320 * zoom
  screenCanvas.height = 170 * zoom
}

$('scale').onclick = (event) => {
  zoom = 5 - zoom
  $('scale').textContent = zoom === 4 ? 'Device Pixels' : 'Monitor Pixels'
  resize()
  draw()
  afterClick(event)
}
$('theme').onclick = (event) => {
  orange = !orange
  $('theme').textContent = orange ? 'Default Theme' : 'Orange Theme'
  appSend('theme ' + (orange ? 'orange' : 'default'))
  send('theme ' + (orange ? 'orange' : 'default'))
  draw()
  afterClick(event)
}
$('live').onclick = (event) => {
  liveView = !liveView
  if (liveView) startFrame()
  draw()
  afterClick(event)
}
$('reset').onclick = (event) => {
  const { index } = showing()
  ticked = null
  if (liveView) startFrame()
  else if (index >= 0) z.appReset(index)
  else z.appStart()
  draw()
  afterClick(event)
}
$('language').onchange = () => follow(true)

// The device state and theme that the launcher and the catalogue share.
startFrame()
z.appStart()
resize()
build()
const linked = entries.find((entry) => '#' + entry.slug === location.hash)
if (linked) open(linked.index)
else draw()
focusScreen()
