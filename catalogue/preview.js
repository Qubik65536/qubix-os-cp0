// Run the Zig template's catalogue in the browser, demos and all, and keep the page in step.
ctx = $('screen').querySelector('canvas').getContext('2d')
let zoom = 4
let liveView = false
let timer = null
let ticked = 0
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

function draw() {
  if (liveView) {
    ctx.putImageData(raster(0, 0, [], zoom), 0, 0)
    return
  }
  ctx.putImageData(image(z.appPaint(zoom), zoom), 0, 0)
  schedule()
  follow()
}

// Time goes to the catalogue only while it asks for it, as the runtime gives it.
function schedule() {
  clearTimeout(timer)
  const interval = z.appInterval()
  if (interval < 0) return
  ticked = performance.now()
  timer = setTimeout(() => {
    appSend('tick ' + Math.max(1, Math.round(performance.now() - ticked)))
    draw()
  }, interval)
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

document.addEventListener('keydown', (event) => {
  if (['INPUT', 'SELECT', 'BUTTON', 'A'].includes(event.target.tagName) || event.metaKey || event.altKey) return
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

function open(index) {
  liveView = false
  z.appOpen(index)
  history.replaceState(null, '', '#' + entries[index].slug)
  draw()
}

function resize() {
  const canvas = $('screen').querySelector('canvas')
  canvas.width = 320 * zoom
  canvas.height = 170 * zoom
}

$('scale').onclick = () => {
  zoom = 5 - zoom
  $('scale').textContent = zoom === 4 ? 'Device pixels' : 'Monitor pixels'
  $('scale').blur()
  resize()
  draw()
}
$('theme').onclick = () => {
  orange = !orange
  $('theme').textContent = orange ? 'Default theme' : 'Orange theme'
  $('theme').blur()
  appSend('theme ' + (orange ? 'orange' : 'default'))
  send('theme ' + (orange ? 'orange' : 'default'))
  draw()
}
$('live').onclick = () => {
  liveView = !liveView
  if (liveView) startFrame()
  $('live').setAttribute('aria-pressed', liveView)
  $('live').blur()
  draw()
}
$('reset').onclick = () => {
  $('reset').blur()
  const { index } = showing()
  if (index >= 0) z.appReset(index)
  else z.appStart()
  draw()
}
$('language').onchange = () => {
  $('language').blur()
  follow(true)
}

// The device state and theme that the launcher and the catalogue share.
startFrame()
z.appStart()
resize()
build()
const linked = entries.find((entry) => '#' + entry.slug === location.hash)
if (linked) open(linked.index)
else draw()
