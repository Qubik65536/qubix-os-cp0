// Share the Zig renderer, themes and bitmap font across the offline sketches.
const decode = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0))
const font = decode(assets.font)
const z = new WebAssembly.Instance(new WebAssembly.Module(decode(assets.wasm))).exports
const palettes = assets.themes.map((theme) =>
  ['background', 'tile', 'main', 'highlight', 'text', 'name', 'icon', 'text-on-main', 'selected-tile'].map(
    (role) => theme[role],
  ),
)
let orange = false
const $ = (id) => document.getElementById(id)
let ctx

let bg, tile, main, accent, txt, name, icon, on, sel
const memo = new Map()
function rect(x, y, w, h, c) {
  ctx.fillStyle = c
  ctx.fillRect(x, y, w, h)
}
function text(x, y, s, c = txt) {
  for (let ch of s) {
    const key = ch + c
    if (!memo.has(key)) {
      const w = font[4],
        h = font[5],
        a = document.createElement('canvas')
      a.width = w
      a.height = h
      const g = a.getContext('2d'),
        pixel = g.createImageData(w, h),
        pos = 10 + (ch.charCodeAt(0) - font[8]) * w * h
      for (let i = 0; i < w * h; i++) pixel.data[i * 4 + 3] = font[pos + i]
      g.putImageData(pixel, 0, 0)
      g.globalCompositeOperation = 'source-in'
      g.fillStyle = c
      g.fillRect(0, 0, w, h)
      memo.set(key, a)
    }
    ctx.drawImage(memo.get(key), x - font[6] / 4, y - 3, font[4] / 4, font[5] / 4)
    x += 8
  }
}
function box(x, y, w, h, active) {
  rect(x, y, w, h, active ? sel : tile)
  if (active && orange) {
    rect(x, y, w, h, main)
    rect(x + 2, y + 2, w - 4, h - 4, sel)
  } else
    for (let i of [0, 1])
      for (let j of [0, 1]) {
        rect(x + i * (w - 5), y + j * (h - 1), 5, 1, active ? accent : main)
        rect(x + i * (w - 1), y + j * (h - 5), 1, 5, active ? accent : main)
      }
  return active && !orange ? on : name
}
function centered(y, str, c, scale = 1) {
  ctx.save()
  ctx.translate(160 - str.length * 4 * scale, y)
  ctx.scale(scale, scale)
  text(0, 0, str, c)
  ctx.restore()
}
function right(y, str, c = name) {
  text(312 - 8 * str.length, y, str, c)
}
const sendBuf = (str) =>
  new TextEncoder().encodeInto(str, new Uint8Array(z.memory.buffer, z.input(), 2048)).written
function send(t) {
  z.event(sendBuf(t))
}
function keyToZig(k) {
  // The planned two-line result list fits three matches. Reuse the
  // launcher's single-row movement so short lists stop at the edge.
  if (k === 'PageUp' || k === 'PageDown') {
    for (let step = 0; step < 3; step++) keyToZig(k === 'PageUp' ? 'up' : 'down')
    return
  }
  const key = k === ' ' ? 'space' : k === 'escape' ? 'esc' : k
  send('key down ' + key)
  send('key up ' + key)
}
function searchNavigation(event) {
  if (event.getModifierState('Fn')) {
    return { f: 'ArrowUp', x: 'ArrowDown', l: 'PageUp', m: 'PageDown' }[event.key.toLowerCase()]
  }
  if (['PageUp', 'PageDown'].includes(event.key)) return event.key
}
function startFrame() {
  z.start()
  send('theme ' + (orange ? 'orange' : 'default'))
}
// A frame of RGB565 pixels from the Zig side, at a render scale, as an image for the canvas.
function image(pointer, scale) {
  const bytes = new Uint16Array(z.memory.buffer, pointer, 320 * 170 * scale * scale)
  const img = ctx.createImageData(320 * scale, 170 * scale),
    out = img.data
  for (let i = 0, j = 0; i < bytes.length; i++) {
    const v = bytes[i],
      r = v >> 11,
      g = (v >> 5) & 63,
      b = v & 31
    out[j++] = (r << 3) | (r >> 2)
    out[j++] = (g << 2) | (g >> 4)
    out[j++] = (b << 3) | (b >> 2)
    out[j++] = 255
  }
  return img
}
function raster(mode, sel = 0, lines = [], scale = 4) {
  const n = sendBuf(lines.join('\n'))
  return image(z.paint(scale, mode, sel, n), scale)
}
