// Verify reachability, aliases, state guides, and literal pixel parity in the browser.
function runChecks() {
  const check = (v, t) => {
    if (!v) throw Error(t)
  }
  const open = (n) => document.querySelector('[data-id="' + n + '"]').click()
  let count = 0,
    pairs = 0
  check(
    all.length === 72 && new Set(all).size === 72 && new Set(all.map((i) => names[i])).size === 72,
    'unique',
  )
  for (const [q, i] of Object.entries({
    choices: 42,
    confirmation: 52,
    'focus trap': 52,
    toggle: 36,
    kbd: 1,
    drawTitleBar: 0,
    'page dot': 24,
    'data table': 56,
  })) {
    $('lookup').value = q
    $('lookup').oninput()
    check(matches({ q })[0] === i, 'alias ' + q + ' ' + matches({ q }))
  }
  $('lookup').value = ''
  $('lookup').oninput()
  const tabs = initWidget(8)
  widgetAct(tabs,'right')
  check(tabs.value===0,'plain C leaves the file selected')
  widgetAct(tabs,'ctrl+tab')
  check(tabs.value===1,'Ctrl+Tab selects the next file')
  for (let t = 0; t < 2; t++) {
    reset()
    for (const zoomLevel of [1, 4]) {
      zoom = zoomLevel
      function pixels(x, y, w, h) {
        return new Uint32Array(ctx.getImageData(x * 4, y * 4, w * 4, h * 4).data.buffer)
      }
      function match(rect, detail) {
        const a = pixels(...rect)
        act('tab')
        const b = pixels(...rect)
        check(
          state().data[state().id].context && a.every((v, i) => v === b[i]),
          detail + ' ' + zoomLevel + ' ' + orange,
        )
        act('tab')
        pairs++
      }
      open(0)
      match([0, 0, 320, 19], 'title')
      for (const k of ['clock', 'charge', 'full', 'z']) {
        act(k)
        match([0, 0, 320, 19], k)
      }
      for (const i of [1, 24]) {
        open(i)
        for (let j = 0; j < (i === 1 ? 3 : 2); j++) {
          match([0, 153, 320, 17], 'hint ' + i + ' ' + j)
          act('c')
        }
      }
      function frame(events, label) {
        const current = pixels(0, 0, 320, 170)
        startFrame()
        events.forEach(keyToZig)
        showNative(0)
        const expected = pixels(0, 0, 320, 170)
        check(
          current.every((v, j) => v === expected[j]),
          label,
        )
        pairs++
      }
      for (const id of [2, 3]) {
        open(id)
        const steps =
          id === 2 ? ['c', 'c', 'c', 'x', 'z'] : ['down', 'down', 'down', 'down', 'down', 's', 's', 'h']
        const events = id === 2 ? [] : [' ']
        frame(events, 'initial ' + id)
        for (const k of steps) {
          act(k)
          events.push(k)
          frame(events, 'move ' + k)
        }
        act('enter')
        frame([...events, 'enter'], 'placeholder')
        act('escape')
        frame(events, 'return')
        act('guide')
        act('escape')
        frame(events, 'guide')
        act('escape')
      }
      open(13)
      const icon = pixels(148, 73, 24, 24)
      act('tab')
      check(
        pixels(14, 34, 24, 24).every((v, j) => v === icon[j]),
        'icon centred',
      )
      act('tab')
      reset()
    }
    reset()
    const grid = state()
    for (const k of ['z', 'f']) act(k)
    check(grid.group === 0, 'grid stops at the top left')
    for (const k of ['c', 'c', 'c']) act(k)
    check(grid.group === 6, 'C past the right edge turns the page')
    act('z')
    check(grid.group === 2, 'Z past the left edge comes back')
    for (const k of ['x', 'c']) act(k)
    check(grid.group === 9, 'turning keeps the row')
    for (const k of ['c', 'c', 'c', 'x', 'tab']) act(k)
    check(grid.group === 11, 'grid stops at the bottom right and ignores Tab')
    for (const id of all) {
      reset()
      const s = state(),
        g = groupOf(id)
      if (g >= 6) for (let k = 0; k < 3; k++) act('c')
      if (g % 6 >= 3) act('x')
      for (let k = 0; k < g % 3; k++) act('c')
      act('enter')
      for (let k = 0; k < members(g).indexOf(id); k++) act('x')
      act('enter')
      check(s.id === id, 'categories ' + id)
      count++
      act('escape')
      act(' ')
      s.q = names[id]
      act('enter')
      check(s.id === id, 'search ' + id)
      count++
      open(id)
      check(s.id === id, 'open ' + id)
      count++
      let d = s.data[id]
      act('guide')
      check(d.help, 'guide ' + id)
      act('escape')
      check(!d.help && s.id === id, 'back ' + id)
      if (id >= 36) {
        for (let j = 0; j < (id === 36 ? 4 : 3); j++) {
          act('c')
          act('enter')
          act('x')
        }
      }
    }
    $('theme').click()
  }

  // The labels must occupy three separate rows, including while an attachment is shown.
  for (let theme = 0; theme < 2; theme++) {
    reset()
    open(69)
    for (let variant = 0; variant < 3; variant++) {
      for (let row = 0; row < 3; row++) {
        const x = row === 1 ? 104 : 9
        const y = 54 + 24 * row
        const pixels = ctx.getImageData((x + 6) * 4, (y + 3) * 4, 190 * 4, 15 * 4).data
        const background = ctx.getImageData((x + 4) * 4, (y + 9) * 4, 1, 1).data
        let ink = 0
        for (let p = 0; p < pixels.length; p += 4)
          if (
            Math.abs(pixels[p] - background[0]) +
              Math.abs(pixels[p + 1] - background[1]) +
              Math.abs(pixels[p + 2] - background[2]) >
            60
          )
            ink++
        check(ink > 160, 'empty message row ' + row + ' state ' + variant + ' theme ' + theme)
      }
      act('x')
    }
    $('theme').click()
  }
  open(36)
  check($('source').href.endsWith('/docs/design.md#component-reference'), 'component guide')
  liveButton()
  act(' ')
  const pageKeys = () => Array.from($('keys').children).filter((b) => b.textContent.includes('Page'))
  check(pageKeys().length === 2, 'page keys in launcher search')
  pageKeys()[1].click()
  act('enter')
  check(z.view() === 2 && !pageKeys().length, 'hide page keys inside an app')
  liveButton()
  return 'PASS ' + count + ' routes, ' + pairs + ' pixel pairs and 18 message rows'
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
