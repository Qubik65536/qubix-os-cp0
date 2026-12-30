// Exercise the complete first-boot sketches in the browser with ?test.

// The words that a line of the canvas is most like, when each is drawn there in turn.
function closestText(x, y, words, ink, paper) {
  const width = 8 * Math.max(...words.map((word) => word.length))
  const pixels = () => ctx.getImageData(x * 4, y * 4, width * 4, 12 * 4).data
  const seen = pixels()
  const differences = words.map((word) => {
    rect(x, y - 2, width, 16, paper)
    text(x, y, word, ink)
    return pixels().reduce((sum, value, i) => sum + Math.abs(value - seen[i]), 0)
  })
  return words[differences.indexOf(Math.min(...differences))]
}
// Search and the Settings example name a theme after its main colour, as Settings does.
function checkThemeNames(check, enter) {
  const cv = $('lcd')
  const names = ['#56728B', '#FF7E30', 'Default', ' Orange']
  for (const theme of [0, 1]) {
    const d = fresh(2)
    d.theme = theme
    openStop(d, stopIndex('search'))
    enter(d, 'Space', 't', 'h', 'e', 'm', 'e')
    paint(d, cv)
    check(closestText(250, 68, names, theme ? accent : on, sel) === names[theme], 'Search names theme ' + theme)
    openStop(d, stopIndex('settings'))
    enter(d, 'Enter')
    paint(d, cv)
    check(closestText(250, 72, names, txt, tile) === names[theme], 'Settings names theme ' + theme)
  }
}
// The tour script is not the oracle. Compare its output to independent Zig input sequences.
function checkControls(check, enter) {
  const cv = $('lcd')
  let pairs = 0
  function same(d, events, label) {
    paint(d, cv)
    // Compare the complete launcher layer independently of the practice hints.
    const practice = ctx.getImageData(0, 0, cv.width, cv.height)
    if (d.view === 'demo' && !d.lock) drawDemo(d)
    const actual = new Uint32Array(ctx.getImageData(0, 0, cv.width, cv.height).data.buffer)
    startFrame()
    for (const key of events) {
      if (key === 'lock') {
        send('key down tab')
        z.wait(3000)
        send('key up tab')
      } else keyToZig(key)
    }
    const expected = new Uint32Array(raster(0).data.buffer)
    const visible = new Uint32Array(practice.data.buffer)
    check(
      visible.every((v, i) => v === expected[i] || (d.view === 'demo' && i >= 153 * 4 * cv.width)),
      label + ' live screen',
    )
    check(
      actual.every((v, i) => v === expected[i]),
      label + ' in theme ' + d.theme,
    )
    pairs++
  }
  for (const theme of [0, 1]) {
    for (const id of ['home', 'style', 'quick', 'search', 'desktop']) {
      const d = fresh(2)
      d.theme = theme
      if (id === 'desktop') act(d, 'finish')
      else openStop(d, stopIndex(id))
      enter(d, 'c')
      same(d, ['right'], id + ' C goes right')
      enter(d, 'ArrowLeft', 'x', 'ArrowRight', 'f')
      same(d, ['right'], id + ' arrows and plain keys')
      enter(d, 'Tab')
      same(d, ['right', 'tab'], id + ' tap Tab')
      enter(d, 'Escape')
      same(d, ['right'], id + ' Esc closes the menu')
      enter(d, 'Hold-Tab')
      same(d, ['right', 'lock'], id + ' hold Tab')
      enter(d, 'Enter', 'Tab', 'c', 'Enter')
      check(d.lock?.focus === 'locked', id + ' interrupted unlock')
      enter(d, 'Tab', 'Enter')
      if (id === 'style') enter(d, 'Escape')
      same(d, ['right'], id + ' unlock preserves tile')
      enter(d, 'Enter')
      same(d, ['right', 'enter'], id + ' Enter opens selection')
      enter(d, 'Hold-Tab', 'Tab', 'Enter')
      same(d, ['right', 'enter'], id + ' unlock preserves app')
      enter(d, 'Escape', 'Space', 'f', 'x', 'z', 'c')
      check(d.trial.typed === 'fxzc' && d.trial.search, id + ' letters type in Search')
      same(d, ['right', ' ', 'f', 'x', 'z', 'c'], id + ' text input')
      enter(d, 'Hold-Tab', 'Tab', 'Enter')
      same(d, ['right', ' ', 'f', 'x', 'z', 'c'], id + ' unlock preserves query')
      enter(d, 'Escape', 'ArrowRight', 'c')
      if (id === 'home') enter(d, 'Escape')
      same(d, ['right', 'right', 'right'], id + ' page turn')
      check(d.theme === theme, id + ' theme unchanged')
    }
    const d = fresh(2)
    d.theme = theme
    openStop(d, stopIndex('search'))
    enter(d, 'Space', 'PageDown')
    same(d, [' ', 'down', 'down', 'down'], 'page down three results')
    enter(d, 'PageUp', 'PageUp')
    same(d, [' '], 'stop at first result')
    enter(d, 's', 's', 'PageDown')
    same(d, [' ', 's', 's', 'down', 'down'], 'stop at last result on a short page')
    enter(d, 'l', 'm')
    check(d.trial.typed === 'sslm', 'plain L and M type in Search')
    openStop(d, stopIndex('ir'))
    enter(d, 'r')
    check(!d.trial.soundRemote, 'R leaves the remote alone')
    enter(d, 'Tab', 'Hold-Tab', 'Tab', 'Enter')
    check(d.trial.soundRemote && !d.lock, 'lock preserves Sound remote')
    enter(d, 'Tab', 'n')
    check(d.trial.complete && d.trial.pos === 1, 'TV page two')
    openStop(d, stopIndex('sound'))
    enter(d, 'r', 'Space')
    check(!d.trial.recording && d.trial.pos === 1, 'record with R and save with Space')
    enter(d, 'Space', 'r')
    check(!d.trial.recording && d.trial.pos === 1, 'record with Space and save with R')
    openStop(d, stopIndex('pins'))
    enter(d, 'c', 'z', 'c', 'c')
    check(!d.seen.has(d.stop) && z.homeSelection() === 2, 'page progress follows the cursor')
    enter(d, '2')
    same(d, ['right', 'enter'], 'position 2 opens Files')
    enter(d, 'Escape', '7')
    same(d, ['right', 'right', 'right', 'right', 'right', 'enter'], '7 opens Messages until GPS has it')
    check(!d.trial.tried.has('7'), 'the key of Messages is not the goal')
    // Page four has five tiles.
    enter(d, 'Escape', 'c', 'c', 'c', 'c', 'c', 'c', 'c', '6')
    check(d.trial.focus === 'home' && z.homePage() === 3, 'unoccupied tile')
    const gps = ['right', 'right', 'right', 'right', 'enter']
    enter(d, 'z', 'z', 'z', 'z', 'z', 'z', '2')
    same(d, gps, '2 opens GPS on page two')
    enter(d, 'Escape', 'c', 'Tab', 'Escape')
    check(!inMenu(d.trial) && !d.trial.assigned, 'Esc closes the menu')
    enter(d, 'Tab', 'x', 'Enter', 'Escape', 'Enter', '7')
    check(!inMenu(d.trial) && d.trial.assigned, 'Favourite key from the menu')
    enter(d, 'z', 'z', '7')
    same(d, gps, '7 opens GPS on page one')
    enter(d, 'Escape')
    check(d.seen.has(d.stop), 'tried assigned favourite and both tile positions')
    openStop(d, stopIndex('home'))
    enter(d, 'c', 'Tab')
    check(d.view === 'demo' && inMenu(d.trial), 'Tab opens the menu of a tile')
    enter(d, 'Escape')
    check(d.view === 'demo' && !inMenu(d.trial), 'Esc closes it before it opens the guide')
    enter(d, 'a')
    check(d.trial.focus === 'all', 'A opens All apps')
    enter(d, 'Escape')
    check(d.view === 'demo' && d.trial.focus === 'home', 'Esc goes back to Home before it opens the guide')
    openStop(d, stopIndex('keyboard'))
    enter(d, 'Enter', 'Ctrl+Esc')
    check(d.trial.pos === 1 && !d.trial.sentEsc, 'Ctrl+Esc does not open Modes')
    enter(d, 'Fn+Esc', 'Fn+Space', 'Escape')
    check(d.trial.sentEsc && d.trial.pos === 1, 'send Escape and cancel Modes')
    enter(d, 'Escape')
    check(!d.trial.pos && !d.trial.sentEsc, 'Esc returns to Devices')
    enter(d, 'Enter', 'Fn+Space', '2', 'Escape', 'Fn+Space', 'Escape')
    check(d.trial.pos === 3, 'cancel back to Mouse')
    enter(d, 'Hold-Esc')
    check(stopOf(d).id === 'home', 'hold Escape goes Home')
    openStop(d, stopIndex('editor'))
    enter(d, 'Enter', 'Tab')
    check(!d.trial.notes && d.trial.pos === 1, 'plain Tab keeps the file')
    enter(d, 'Ctrl+M', 'ArrowDown')
    check(d.trial.mark && d.trial.selected, 'Ctrl+M and a move select text')
    enter(d, 'Ctrl+F')
    check(d.trial.pos === 1, 'find waits for the copy')
    enter(d, 'Ctrl+C')
    check(d.trial.copied && !d.trial.mark && !d.trial.selected, 'Ctrl+C copies and clears the mark')
    enter(d, 'Ctrl+Tab', 'Hold-Tab', 'Tab', 'Enter')
    check(!d.lock && d.trial.notes, 'notes survive lock')
    enter(d, 'Ctrl+Tab', 'Ctrl+F')
    check(!d.trial.notes && d.trial.complete, 'return to draft and find')
    openStop(d, stopIndex('camera'))
    enter(d, '7', '8')
    check(!d.trial.zoomed && !d.trial.gallery, 'retired camera shortcuts')
    enter(d, 'c', 'Enter', '4')
    check(d.trial.gallery === 4 && d.trial.photos.at(-1) === 'camera-zoom', 'review saved zoom')
    enter(d, 'z')
    check(d.trial.gallery === 3 && d.trial.zoomed, 'gallery navigation keeps the viewfinder zoom')
    enter(d, 'Escape')
    check(!d.trial.gallery && d.trial.zoomed, 'close gallery keeps framing')
    enter(d, 'z')
    check(!d.trial.zoomed && d.trial.complete, 'full frame')
    openStop(d, stopIndex('switch'))
    enter(d, 'Alt+Tab')
    check(d.trial.selection == null, 'Alt+Tab is free')
    enter(d, 'Fn+Tab', 'z')
    check(d.trial.selection === 5, 'from Editor wrap left to Settings')
    enter(d, 'how', 'Escape', 'c', 'z', 'z')
    check(d.trial.selection === 4, 'help preserves switcher position')
    enter(d, 'Escape')
    check(d.view === 'demo' && d.trial.selection == null && !d.trial.complete, 'cancel back to Editor')
    enter(d, 'Fn+Tab')
    for (let i = 0; i < 6; i++) {
      check(d.trial.selection === i, 'browse all switcher screens')
      paint(d, cv)
      enter(d, 'c')
    }
    enter(d, 'Backspace')
    check(d.trial.open.length === 6 && d.error, 'Editor stays open')
    enter(d, 'z', 'Backspace')
    check(d.trial.open.length === 5 && d.trial.open[d.trial.selection] === 4, 'closing Settings selects GPS')
    enter(d, 'z', 'Enter')
    check(d.trial.origin === 3 && !d.trial.complete, 'resuming another app is not the goal')
    enter(d, 'Fn+Tab', 'c')
    check(d.trial.open[d.trial.selection] === 4, 'the switcher opens on the app in front')
    enter(d, 'Enter', 'Escape', 'Fn+Tab', 'c', 'Escape')
    check(d.trial.origin === 4 && d.trial.complete && d.trial.selection == null, 'cancel back to GPS')
    openStop(d, stopIndex('gps'))
    enter(d, 'c', 'c', 'Hold-Esc')
    check(d.trial.away === 'home', 'hold Esc leaves GPS recording')
    enter(d, 'Space', 'x', 'e', 'd', 'Backspace')
    check(d.trial.away === 'search' && d.trial.typed === 'e', 'Search finds Editor')
    enter(d, 'Enter', 'Fn+Tab')
    check(d.trial.away === 'switcher' && d.trial.strip === 1, 'the switcher opens on Editor')
    enter(d, 'Escape')
    check(d.trial.away === 'editor', 'Esc returns to Editor')
    enter(d, 'Fn+Tab', 'z', 'Enter')
    check(d.trial.back && !d.trial.away && d.trial.complete, 'GPS kept recording behind Editor')
    openStop(d, stopIndex('quick'))
    enter(d, 'c', 'd', 'f', 'c', 'c', 'x', 'ArrowRight')
    paint(d, cv)
    check(d.trial.controls.values.join() === '1,0,0,1,80,40' && d.theme === theme, 'mute and brightness')
    enter(d, 'z', 'Escape')
    check(d.trial.controls.values[4] === 70, 'Z lowers brightness')
    same(d, ['right'], 'closing controls preserves tile')
    enter(d, 'Space', 'Ctrl+Space', 's', 'Hold-Tab', 'Tab', 'Enter')
    check(d.trial.search && d.trial.spell === 's', 'lock preserves composition')
    enter(d, 'Hold-Esc')
    same(d, [], 'hold Esc resets Home')
  }
  const d = fresh(2)
  act(d, 'look')
  enter(d, 'x', 'c')
  check(!d.theme && !d.sounds, 'C affects only the selected row')
  enter(d, 'f', 'c')
  check(d.theme === 1, 'Theme row changes theme')
  act(d, 'Escape')
  check(!d.theme && d.sounds, 'cancel preferences')
  openStop(d, stopIndex('messages'))
  enter(d, 'Tab', 'Hold-Space', 'Escape', 'Tab')
  check(d.view === 'demo' && stopOf(d).id === 'messages' && !d.trial.pos, 'Tab returns to chat')
  for (const id of ['gps', 'scope', 'radio', 'store']) {
    openStop(d, stopIndex(id))
    const position = () => (id === 'store' ? d.trial.tab : d.trial.pos)
    enter(d, 'c', 'ArrowRight')
    check(position() === 2, id + ' next view')
    if (d.view === 'card') act(d, 'Escape')
    enter(d, 'z', 'ArrowLeft')
    check(position() === 0, id + ' previous view')
  }
  enter(d, 'Space', ...'fxzc')
  check(d.trial.typed === 'fxzc' && d.trial.tab === 0, 'Store query does not switch tabs')
  openStop(d, stopIndex('input'))
  act(d, 'n')
  check(d.trial.files && d.error, 'this example renames')
  enter(d, 'Tab', 'r')
  check(d.trial.moreKeys && !d.trial.files && d.trial.typed === 'Hello', 'Tab shows the file keys and R renames')
  act(d, ' ')
  act(d, '?')
  act(d, 'help')
  check(d.view === 'how', 'Fn+H opens the steps from a text field')
  act(d, 'Escape')
  check(d.trial.typed === 'Hello ?' && d.view === 'demo', 'question mark stays in the field')
  act(d, 'Backspace')
  enter(d, 'Ctrl+Space', ...'shijie')
  paint(d, cv)
  // Candidate four begins a new row even if topic groups change size.
  const cell = ctx.getImageData(98 * 4, 124 * 4, 50 * 4, 17 * 4).data
  check(
    cell.some((value, index) => index % 4 === 0 && value > 150),
    'second candidate row',
  )
  enter(d, 'ArrowRight', '1')
  check(d.trial.typed === 'Hello 十届', 'Fn+C pages through candidates')
  return pairs
}

// A long press must not trigger the tap action of the app below the lock.
async function checkLock(check) {
  const d = current()
  const frame = () => {
    paint(d, $('lcd'))
    return new Uint32Array(ctx.getImageData(0, 0, 1280, 680).data.buffer)
  }
  for (const [i, stop] of stops.entries()) {
    openStop(d, i)
    if (stop.id === 'style') {
      act(d, 'Hold-Tab')
      check(d.lock, 'lock before moving')
      act(d, 'Tab')
      act(d, 'Enter')
      check(!d.lock && d.trial.complete, 'unlock without picking a tile')
      continue
    }
    if (stop.id === 'pins') act(d, 'Tab')
    else for (const key of stop.keys.slice(0, -1)) act(d, key)
    const before = frame()
    act(d, 'Hold-Tab')
    const screen = frame()
    check(d.lock && screen.some((v, n) => v !== before[n]), stop.id + ' lock')
    for (const key of ['Enter', 'Escape', 'Tab', 'Enter']) act(d, key)
    check(!d.lock && frame().every((v, n) => v === before[n]), stop.id + ' restore')
  }
  openStop(d, stopIndex('messages'))
  render()
  const tab = (type) => $('lcd').dispatchEvent(new KeyboardEvent(type, { key: 'Tab', bubbles: true }))
  tab('keydown')
  await new Promise((resolve) => setTimeout(resolve, 1200))
  tab('keyup')
  check(!d.lock && !d.trial.pos, 'a hold given up early does nothing')
  tab('keydown')
  await new Promise((resolve) => setTimeout(resolve, 3050))
  check(d.lock?.focus === 'locked' && !d.trial.pos, 'holding Tab locks before release without changing chat')
  tab('keyup')
  check(d.lock?.focus === 'locked', 'release is not a tap')
  tab('keydown')
  tab('keyup')
  act(d, 'Enter')
  check(!d.lock && !d.trial.pos, 'return to chat')
  tab('keydown')
  tab('keyup')
  check(d.trial.pos === 1, 'short Tab still opens Talk')
  act(d, 'Escape')
  const stop = d.stop
  for (const k of ['Hold-Tab', 'Tab', 'Enter']) act(d, k)
  check(!d.lock && d.view === 'card' && d.stop === stop, 'locking on the guide does not skip a lesson')
}

// Follow the highlighted controls through the browser. Never use the lesson's answer sequence here.
function walkVisibleControls(check) {
  const d = current()
  const sendKey = (key, mods = {}) => {
    for (const type of ['keydown', 'keyup'])
      $('lcd').dispatchEvent(new KeyboardEvent(type, { key, bubbles: true, ...mods }))
  }
  const clean = (id) => {
    const copy = [$('guide'), $('assist'), $('actions'), $('pad'), $('scope')]
      .map((el) => el.textContent)
      .join(' ')
    check(
      !/https?:\/\/|reference project|github[.]com|M5Stack|preview ·|undecided|undefined|example only|still open/i.test(
        copy,
      ),
      id + ' leaked design notes',
    )
  }
  const view = $('lcd')
  let count = 0
  for (const onScreen of [true, false]) {
    for (const { id } of stops) {
      openStop(d, stopIndex(id))
      render()
      check(!$('steps').hidden && tasksToTry[stopOf(d).id].length <= 38, id + ' starting screen')
      // Before the first key, the title and all app rows must be visible.
      const opening = new Uint32Array(ctx.getImageData(0, 0, view.width, 612).data.buffer)
      drawDemo(d)
      const app = new Uint32Array(ctx.getImageData(0, 0, view.width, 612).data.buffer)
      check(
        opening.every((v, n) => v === app[n]),
        id + ' visible app before input',
      )
      render()
      clean(id)
      if (id === 'search') {
        sendKey(' ')
        for (const key of ['x', 'f', 'm', 'l']) sendKey(key, { modifierFn: true })
        check(!d.trial.typed && d.trial.pagedUp, 'Fn navigation preserves the query')
        sendKey('Escape')
        openStop(d, stopIndex(id))
        render()
      }
      if (id === 'sound') {
        sendKey(' ', { repeat: true })
        sendKey('r', { repeat: true })
        check(!d.trial.recording && !d.trial.pos, 'held recorder keys do not toggle')
      }
      if (id === 'switch') {
        check($('steps').textContent.includes('hold Fn and tap Tab'), 'switch opening keys')
        sendKey('Escape')
        clean(id)
        check($('guide').textContent.includes('Fn+Tab'), id + ' paused shortcut')
        sendKey('Escape')
      }
      for (let i = 0; i < 24 && !d.trial.complete; i++) {
        clean(id)
        const buttons = document.querySelectorAll('#pad .primary,#actions .primary')
        check(buttons.length === 1, id + ' step ' + i + ' must have one next action')
        const button = buttons[0],
          label = button.textContent
        if (onScreen || label === 'Hold Tab' || label === 'Hold Esc') button.click()
        else if (label === 'Ctrl+Space') sendKey(' ', { ctrlKey: true })
        else if (label.startsWith('Fn+') || label === 'Ctrl+Tab') {
          if (label === 'Ctrl+Tab') sendKey('Tab', { ctrlKey: true })
          else
            sendKey(
              { 'Fn+L': 'l', 'Fn+M': 'm', 'Fn+X': 'x', 'Fn+Esc': 'Escape', 'Fn+Tab': 'Tab', 'Fn+Space': ' ' }[label],
              { modifierFn: true },
            )
        } else if (/^Ctrl\+[A-Z]$/.test(label)) sendKey(label.at(-1).toLowerCase(), { ctrlKey: true })
        else if (label.startsWith('Esc ·')) sendKey('Escape')
        else if (label === 'Hold Space' || label === 'Space') sendKey(' ')
        else if (/^[FXZC] /.test(label)) sendKey(label[0].toLowerCase())
        else {
          check(
            label.length === 1 || ['Enter', 'Tab', 'F6', 'Backspace'].includes(label),
            id + ' impossible key ' + label,
          )
          sendKey(label)
        }
        count++
      }
      check(d.trial.complete && d.view === 'card' && stopOf(d).id === id, id + ' opens recap')
      check($('actions').querySelector('.primary').textContent === 'Enter · Next Example', id + ' next key')
      sendKey('Escape')
      check(d.view === 'demo' && d.trial.complete, id + ' resumes the completed exercise')
      check(
        $('progress').value === d.seen.size && $('goal').textContent.includes(nextExample(d)),
        id + ' progress and next example',
      )
      if (id === 'messages') {
        const seen = d.seen.size
        sendKey('Tab')
        check(!d.trial.pos && d.trial.complete, 'return to chat after talking')
        Array.from($('actions').children)
          .find((b) => b.textContent === 'Try Again')
          .click()
        check(!d.trial.complete && d.seen.size === seen, 'retry keeps tour progress')
      }
      clean(id)
    }
  }

  openStop(d, stopIndex('settings'))
  render()
  check(exerciseHints(d).includes('Open Display'), 'name the selected category')
  check($('steps').textContent.includes('Tap C once'), 'distinguish key tap from timeout duration')
  sendKey('c')
  check(!d.trial.pos && !d.trial.complete, 'changing the timeout requires opening Display')
  sendKey('Enter')
  check(
    timeoutChoices[d.trial.timeout] === '2 min' && /Tap C once.*2 min.*5 min/.test($('guide').textContent),
    'timeout starts at 2 min',
  )
  sendKey('c')
  check(timeoutChoices[d.trial.timeout] === '5 min' && !d.trial.complete, 'one tap sets 5 min')
  sendKey('Escape')
  check(
    d.trial.complete && !d.trial.pos && timeoutChoices[d.trial.timeout] === '5 min',
    'summary keeps 5 min',
  )
  sendKey('Escape')
  sendKey('Enter')
  for (const n of [2, 1, 0, 0]) {
    sendKey('z')
    check(d.trial.timeout === n, 'step down through timeout choices')
  }
  sendKey('Escape')
  sendKey('Enter')
  for (const n of [1, 2, 3, 3]) {
    sendKey('c')
    check(d.trial.timeout === n, 'step up through timeout choices')
  }
  openStop(d, stopIndex('quick'))
  render()
  check(
    /D.*six rows.*Esc.*Home.*Space.*quick.*Enter.*8 rows.*3.*Airplane.*7.*EXT/.test($('steps').textContent),
    'complete route',
  )
  sendKey('d')
  check(d.trial.pos === 1 && /Esc.*Home/.test($('guide').textContent), 'D opens the panel directly')
  sendKey('3')
  check(d.trial.pos === 1 && /Esc.*Home/.test($('guide').textContent), 'cannot reorder in panel')
  check(/Esc.*Home.*Space/.test(exerciseHints(d)), 'device shows how to leave the panel')
  sendKey('Escape')
  check(exerciseHints(d).includes('Spc|Type quick'), 'show search from Home')
  sendKey(' ')
  for (const letter of 'quick') sendKey(letter)
  check(exerciseHints(d).includes('Ent|Edit All 8 Rows'), 'show how to edit')
  sendKey('Enter')
  check(exerciseHints(d).includes('3|Pick Airplane'), 'name first control')
  sendKey('3')
  check(exerciseHints(d).includes('7|Swap in EXT Power'), 'name spare')
  sendKey('Escape')
  check(d.trial.pos === 2 && !d.trial.controls.swapped, 'cancel pick')
  sendKey('3')
  sendKey('7')
  check(
    d.trial.complete && d.trial.controls.swapped && d.trial.controls.row === 2,
    'swap without opening help',
  )
  return count
}
// Compare the finished bar against the unmodified key hints at the LCD scale.
function checkCompletionBars(check, enter) {
  const d = fresh(2)
  let bars = 0
  for (const theme of [0, 1]) {
    d.theme = theme
    for (const [i, stop] of stops.entries()) {
      openStop(d, i)
      enter(d, ...stop.keys)
      check(d.trial.complete && d.view === 'card', stop.id + ' recap')
      enter(d, 'Escape')
      paint(d, $('lcd'))
      const native = new Uint32Array(raster(8, 0, ['', exerciseHints(d)]).data.buffer)
      const actual = new Uint32Array(ctx.getImageData(0, 154 * 4, 1280, 16 * 4).data.buffer)
      const edge = ['home', 'style', 'pins'].includes(stop.id) ? dotsLeft : 320
      let lastHint = 0,
        firstChange = 1280
      for (let n = 0; n < actual.length; n++) {
        const x = n % 1280
        if (x >= edge * 4) continue
        const at = n + 154 * 4 * 1280
        if (native[at] !== native[at - x]) lastHint = Math.max(lastHint, x)
        if (native[at] !== actual[n]) firstChange = Math.min(firstChange, x)
      }
      check(
        firstChange < edge * 4 && firstChange - lastHint >= 4 * 4,
        stop.id + ' completion fits after hints',
      )
      bars++
    }
  }
  return bars
}
async function checkSetup() {
  const check = (v, msg) => {
    if (!v) throw Error(msg)
  }
  const enter = (d, ...keys) => keys.forEach((k) => act(d, k))
  checkThemeNames(check, enter)
  const pairs = checkControls(check, enter)
  const bars = checkCompletionBars(check, enter)
  const last = (d) => {
    d.row = fields(d).length - 1
    act(d, 'Enter')
  }
  function section(d, k) {
    check(d.view === k, k + ' expected, saw ' + d.view)
    paint(d, $('lcd'))
  }
  for (const source of [0, 1, 2]) {
    const d = fresh(source)
    check(d.view === 'typing' && d.beat === 0, 'launcher greeting before OS')
    enter(d, 'h', 'i', 'Enter')
    check(d.view === 'guide' && !d.lesson && d.range[1] === essentials, 'essential lessons after greeting')
    enter(d, 'a', '0')
    if (source) {
      check(d.view === 'home' && steps(d).length === 0, 'Linux already configured')
      openStep(d, 'account')
      check(d.view === 'home', 'no account changes')
    } else {
      section(d, 'zone')
      last(d)
      check(d.view === 'zone' && d.error, 'a place is required')
      d.row = 0
      enter(d, ...'kat', 'Tab', 'Enter')
      check(values(d).zone === 'Kathmandu UTC+5:45' && d.row === fields(d).length - 1, 'pick a place')
      act(d, 'Enter')
      section(d, 'device')
      enter(d, 'sample', 'Enter', 'Enter')
      section(d, 'account')
      enter(d, 'sample', 'Enter', 'Enter', 'Enter', 'Enter')
      section(d, 'network')
      last(d)
      section(d, 'clock')
      check(d.sync === 1, 'offline clock')
      last(d)
      section(d, 'ssh')
      check(!d.ssh, 'incoming SSH')
      last(d)
      section(d, 'review')
      check(fields(d).length === 7, 'only OS fields')
      last(d)
      check(d.view === 'confirm', 'review choices')
      enter(d, 'Escape', 'Enter', 'Enter')
      check(d.view === 'applying', 'apply')
      simulateApply(d)
      check(d.view === 'restart', 'restart')
      act(d, 'Enter')
    }
    check(d.view === 'home' && d.offer, 'Home offers the tour')
    paint(d, $('lcd'))
    enter(d, 'c', 'Enter')
    check(d.view === 'guide' && d.lesson === essentials, 'the tour starts with the remaining lessons')
    act(d, '0')
    check(d.view === 'demo' && !d.stop && !d.complete && !d.offer, 'skip only the keyboard lessons')
    enter(d, 'c', 'Escape')
    check(d.view === 'card' && !d.seen.has(0), 'pause without credit')
    enter(d, 'Escape', 'c', 'c')
    check(d.view === 'card' && d.trial.complete, 'resuming and finishing opens recap')
    enter(d, 'Escape', 'z', 'c')
    check(d.view === 'demo' && d.trial.page === 1, 'no repeated interruption')
    act(d, 'Escape')
    check(d.seen.has(0) && d.view === 'card', 'first exercise')
    act(d, 'look')
    check(fields(d).length === 3 && !fields(d).some((r) => r.title === 'Input'), 'both inputs')
    enter(d, 'c', 'Enter', 'c', 'Enter', 'Enter')
    check(d.theme && !d.sounds && d.view === 'card', 'preferences and return')
    act(d, 'finish')
    check(d.view === 'home' && !d.offer, 'the tour ends at Home')
    enter(d, 'tour', 'skip', 'finish')
    check(d.view === 'home', 'tour replay cannot configure Linux')
    enter(d, 'guide', 'skip')
    check(d.view === 'home', 'replay')
    act(d, 'look')
    check(d.view === 'look' && steps(d).length === 0, 'preferences after setup')
  }
  for (const source of [0, 1, 2]) {
    $('source').selectedIndex = source
    resetAll()
    const tour = current()
    check(tour.view === 'typing' && !tour.beat, 'tour starts at greeting')
    const run = (indices) => {
      for (const i of indices) {
        check(tour.view === 'demo' && tour.stop === i, 'wrong stop ' + i)
        enter(tour, ...stops[i].keys)
        check(tour.view === 'card' && tour.trial.complete, 'return after success ' + i)
        paint(tour, $('lcd'))
        const trial = tour.trial
        enter(tour, 'Escape')
        check(tour.view === 'demo' && tour.trial === trial, 'resume ' + i)
        for (let n = 0; n < 5 && tour.view === 'demo'; n++) act(tour, 'Escape')
        check(tour.view === 'card', 'return from nested view ' + i)
        act(tour, 'Enter')
      }
    }
    enter(tour, 'x', 'Enter')
    check(tour.error && tour.letters === '' && tour.view === 'typing', 'typo recovery')
    const lessonsByButton = (from, to) => {
      render()
      for (let i = from; i < to; i++) {
        check(tour.lesson === i && tour.view === 'guide', 'guided lesson ' + i)
        for (let n = 0; n < 20 && tour.lesson === i && tour.view === 'guide'; n++) {
          const next = document.querySelectorAll('#pad .primary,#actions .primary')
          check(next.length === 1, 'one highlighted key in lesson ' + i)
          next[0].click()
        }
      }
    }
    enter(tour, 'h', 'i', 'Backspace', 'i', 'Enter')
    check(tour.view === 'guide' && tour.lesson === 0, 'essential lessons start before setup')
    lessonsByButton(0, essentials)
    check(tour.view === (source ? 'home' : 'zone'), 'only a fresh image needs OS setup')
    if (!source) {
      scenario(tour, 'fill')
      enter(tour, 'Enter', 'Enter')
      simulateApply(tour)
      act(tour, 'Enter')
    }
    check(tour.view === 'home' && tour.offer && personal(tour), 'Home after setup offers the tour')
    act(tour, 'Enter')
    lessonsByButton(essentials, lessons.length)
    check(tour.complete && tour.view === 'demo' && !tour.stop && !tour.seen.size, 'lessons lead to the first example')
    run(allStops.slice(0, allStops.length / 2))
    check(tour.view === 'typing' && tour.beat === 1, 'midpoint')
    enter(tour, 'Shift', 'q', 'Enter')
    run(allStops.slice(allStops.length / 2))
    check(tour.view === 'typing' && tour.beat === 2, 'finale')
    enter(tour, 'Shift', 'h', 'i', 'Space', 'Shift', 'q', 'u', 'b', 'i', 'x', 'Sym', '1')
    check(tour.letters === 'Hi Qubix!', 'final message')
    act(tour, 'Enter')
    check(tour.view === 'end' && tour.seen.size === stops.length, 'full walkthrough')
    act(tour, 'Enter')
    check(tour.view === 'home' && !tour.offer, 'the summary leads Home')
    const quick = fresh(2)
    enter(quick, 'Tab')
    check(quick.view === 'guide' && quick.range[1] === essentials, 'skip greeting still teaches keyboard')
    enter(quick, 'skip')
    check(quick.view === 'home' && quick.offer, 'skipping the essentials leads Home')
    enter(quick, 'Escape', 'c')
    check(quick.view === 'home' && !quick.offer && quick.trial.keys.length === 1, 'Later closes the offer')
    enter(quick, 'tour', 'skip')
    check(quick.view === 'demo' && quick.stop === 0, 'replaying the tour reaches the first example')
    openTyping(quick, 1)
    act(quick, 'Tab')
    check(quick.stop === allStops.length / 2, 'skip midpoint')
    openTyping(quick, 2)
    enter(quick, 'Tab', 'Enter')
    check(quick.view === 'home', 'skip finale')
    const skip = fresh(0)
    act(skip, 'Escape')
    check(skip.view === 'zone' && skip.offer, 'skipping the welcome preserves OS setup')
  }
  const shortcut = fresh(2)
  enter(shortcut, 'guide', 'skip')
  check(shortcut.view === 'home' && shortcut.offer, 'opening shortcut leads Home without repeating the guide')
  const browse = fresh(2)
  act(browse, 'explore')
  for (let g = 0; g < groups.length; g++) {
    enter(browse, 'Enter', 'Enter')
    for (const n of groupStops(g)) {
      check(browse.view === 'demo' && browse.stop === n, 'topic order')
      for (let j = 0; j < 4 && browse.view === 'demo'; j++) act(browse, 'Escape')
      act(browse, 'Enter')
    }
    check(browse.view === 'library', 'return to topics')
    act(browse, 'c')
  }
  openTyping(browse, 2)
  enter(browse, ...'Hi Qubix!', 'Enter', 'Enter')
  check(browse.view === 'home', 'keyboard and existing installation')
  const d = fresh(0)
  for (let i = 0; i < stops.length; i++) {
    d.browsing = true
    openStop(d, i)
    const trial = d.trial
    paint(d, $('lcd'))
    act(d, 'how')
    check(d.view === 'how' && instructions[stops[i].id].length === 3, 'setup instructions for ' + i)
    for (const step of instructions[stops[i].id])
      check(instructionLines(step).length <= 2, 'instruction fits ' + i)
    paint(d, $('lcd'))
    act(d, 'Escape')
    check(d.view === 'demo' && d.trial === trial, 'back to practice ' + i)
    paint(d, $('lcd'))
    for (const k of stopOf(d).keys) {
      act(d, k)
      paint(d, $('lcd'))
    }
    check(d.view === 'card' && d.seen.has(i), 'topic recap ' + i)
    enter(d, 'Escape')
    if (stopOf(d).id === 'input') check(d.trial.typed === 'Hello 世界!' && !d.trial.cn, 'bilingual text')
    if (stopOf(d).id === 'store') check(d.trial.tab === 2 && d.trial.typed === 'n42', 'Store tabs and code')
    if (escapeTarget(d) === 'guide') {
      enter(d, 'Escape', 'help')
      check(d.view === 'how', 'guide opens help ' + i)
      enter(d, 'Escape', 'Escape')
      check(d.view === 'demo' && d.trial === trial, 'same exercise after help ' + i)
    }
  }
  openStop(d, stopIndex('input'))
  enter(d, 'Tab', 'r', 'Space', 'Ctrl+Space', 'n', 'i', 'h', 'a', 'o', 'Ctrl+Space')
  check(d.trial.cn && d.trial.spell === 'nihao' && d.error, 'pending composition')
  enter(d, '1', 'Ctrl+Space', 'B')
  check(d.trial.typed === 'Hello 你好B', 'keep text')
  for (const i of [stopIndex('search'), stopIndex('store')]) {
    openStop(d, i)
    enter(d, 'Space', 'Ctrl+Space', ...'nihao', '1', 'Ctrl+Space', 'B')
    check(d.trial.typed === '你好B', 'both inputs in Search and Store')
  }
  const draft = fresh(0)
  act(draft, 'finish')
  openStep(draft, 'device')
  enter(draft, 'Ctrl+Space', ...'nihao', '1', 'Enter', 'Enter')
  check(draft.error && draft.name === '你好', 'preserve device name validation')
  openStep(draft, 'network')
  enter(draft, 'Enter', 'x', 'x', 'Enter', ...'shijie', '1', 'Ctrl+Space', 'A')
  check(draft.manual === '世界A', 'bilingual hidden network')
  enter(d, 'guide', 'reference', 'x', 'Escape', 'x')
  check(d.error && d.part === 0, 'incorrect key')
  for (let i = 0; i < lessons.length; i++) {
    check(d.lesson === i, 'lesson ' + i)
    enter(d, ...target(d))
    paint(d, $('lcd'))
    act(d, 'Enter')
  }
  check(d.complete && d.view === 'demo', 'finished guide')
  act(d, 'finish')
  enter(d, ...'syd', 'Tab', 'Enter')
  check(values(d).zone === 'Sydney UTC+11', 'southern summer time follows the place')
  d.row = 0
  enter(d, 'Backspace', 'Backspace', 'Backspace', ...'america')
  check(fields(d).length === 7 && fields(d)[1].title === 'Los Angeles', 'search by tz region')
  const filled = fresh(0)
  act(filled, 'finish')
  scenario(filled, 'fill')
  check(filled.view === 'review' && values(filled).zone === 'London UTC+0', 'sample fill keeps the time zone')
  jump(d, 'review')
  last(d)
  check(d.view === 'zone', 'required step')
  scenario(d, 'match')
  act(d, 'Enter')
  check(!d.confirm && d.error, 'mismatched passwords')
  enter(d, 'Enter', 'Enter')
  check(d.done.has('account'), 'corrected confirmation')
  scenario(d, 'scan')
  enter(d, 'Enter', 'x', 'x', 'Enter')
  check(d.view === 'wifiForm', 'manual network')
  last(d)
  check(d.error, 'network name')
  d.row = 0
  enter(d, 'sample', 'Enter', 'Enter', 'Enter', 'Enter')
  check(d.network === 'Wi-Fi', 'hidden network')
  scenario(d, 'link')
  enter(d, 'x', 'Enter', 'Enter')
  check(d.view === 'netError', 'failed link')
  act(d, 'Enter')
  check(d.view === 'clock', 'retry')
  jump(d, 'network')
  enter(d, 'x', 'Enter', 'x', 'Enter')
  last(d)
  check(d.error, 'incomplete static fields')
  d.row = 0
  enter(d, 'c', 'Enter', 'c')
  last(d)
  check(d.network === 'Ethernet / Manual', 'static network')
  jump(d, 'network')
  enter(d, 'x', 'Enter', 'Enter')
  check(d.network === 'Ethernet / DHCP', 'automatic network')
  scenario(d, 'sync')
  act(d, 'Enter')
  check(d.error && d.sync, 'manual fallback')
  d.date = '2026-02-29'
  last(d)
  check(d.error, 'invalid date')
  d.date = '2028-02-29'
  last(d)
  check(d.done.has('clock'), 'leap day')
  jump(d, 'look')
  enter(d, 'c', 'Escape')
  check(!d.theme, 'cancel theme')
  jump(d, 'ssh')
  enter(d, 'c', 'Escape')
  check(!d.ssh, 'cancel incoming SSH')
  jump(d, 'look')
  act(d, 'c')
  jump(d, 'review')
  check(!d.theme, 'discard unconfirmed preview')
  scenario(d, '')
  reopen(d)
  check(!d.password && !d.confirm && !d.secret && d.view === 'account', 'credential cleared')
  scenario(d, '')
  d.row = steps(d).indexOf('account')
  enter(d, 'Enter', 'clear', 'Escape')
  check(needed(d).includes('account'), 'invalid edit')
  scenario(d, 'apply')
  enter(d, 'Enter', 'Enter')
  simulateApply(d)
  check(d.view === 'failed', 'apply error')
  act(d, 'Enter')
  simulateApply(d)
  check(d.view === 'restart', 'apply retry')
  const r = fresh(0)
  act(r, 'finish')
  scenario(r, 'restart')
  enter(r, 'Enter', 'Enter')
  simulateApply(r)
  act(r, 'Enter')
  check(r.error && r.view === 'restart', 'restart failed')
  act(r, 'Enter')
  check(r.view === 'home', 'restart retry')
  resetAll()
  // Only the screen takes keys, and Shift+F6 leaves it.
  const outside = JSON.stringify(current().typed ?? current().trial)
  check(document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'h', bubbles: true, cancelable: true })), 'the page keeps its keys')
  check(JSON.stringify(current().typed ?? current().trial) === outside, 'keys outside the screen do nothing')
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'F6', shiftKey: true, bubbles: true, cancelable: true }))
  check(document.activeElement.tagName === 'BUTTON', 'Shift+F6 leads to the buttons')
  $('lcd').focus({ preventScroll: true })
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'h', bubbles: true }))
  check(current().letters === 'h', 'browser keyboard')
  $('pad').querySelector('button').click()
  check(current().letters === 'hi', 'onscreen key')
  openTyping(current(), 1)
  for (const [type, key] of [
    ['keydown', 'Shift'],
    ['keyup', 'Shift'],
    ['keydown', 'q'],
  ]) {
    $('lcd').dispatchEvent(new KeyboardEvent(type, { key, bubbles: true }))
  }
  check(current().letters === 'Q', 'tap Shift once')
  resetAll()
  openStop(current(), stopIndex('style'))
  render()
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'c', bubbles: true }))
  check(z.homeSelection() === 1 && !current().theme, 'physical C on lock lesson')
  Array.from($('pad').children)
    .find((b) => b.textContent === 'C →')
    .click()
  check(z.homeSelection() === 2 && !current().theme, 'on-screen C on lock lesson')
  for (const type of ['keydown', 'keyup'])
    $('lcd').dispatchEvent(new KeyboardEvent(type, { key: 'Tab', bubbles: true }))
  check(current().view === 'demo' && current().trial.focus === 'home', 'short Tab stays in launcher')
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  const press = (key, repeat = false) => {
    for (const type of ['keydown', 'keyup'])
      $('lcd').dispatchEvent(new KeyboardEvent(type, { key, repeat, bubbles: true }))
  }
  resetAll()
  for (let source = 0; source < 3; source++) {
    $('source').selectedIndex = source
    $('source').dispatchEvent(new Event('change'))
    $('reset').click()
    for (const k of ['h', 'i', 'Enter']) press(k)
    check(current().view === 'guide' && $('chapters').children.length === essentials, 'essential lessons in setup')
    press('a')
    press('F1')
    press('Escape')
    check(current().part === 1 && current().view === 'guide', 'reference preserves typing')
    press('0')
    check(current().view === (source ? 'home' : 'zone'), 'skipping the essentials')
    takeTour(current())
    render()
    check($('chapters').children.length === lessons.length - essentials, 'remaining lessons in the tour')
    for (const k of ['0', 'c', 'Escape']) press(k)
    check(current().view === 'card' && !current().trial.complete, 'pause before finishing')
    for (const k of ['Escape', 'c', 'c']) press(k)
    press('Enter', true)
    check(current().view === 'card' && current().trial.complete, 'guide ignores repeat')
    press('Enter')
    check(current().view === 'card', 'a quick second Enter stays on the guide')
    press('Escape')
    press('z')
    press('c')
    check(current().view === 'demo' && z.homePage() === 1, 'no repeated interruption')
    press('Escape')
    press('Enter')
    check(current().stop === 1 && current().view === 'demo', 'Enter advances directly')
    openStop(current(), 0)
    enter(current(), 'c', 'c', 'c', 'Tab')
    check(current().view === 'library', 'Tab opens all topics')
    resetAll()
  }
  const actions = walkVisibleControls(check)
  resetAll()
  await checkLock(check)
  resetAll()
  render()
  return (
    'PASS · ' +
    actions +
    ' visible actions using buttons and keyboard, ' +
    bars +
    ' completion bars, ' +
    pairs +
    ' launcher frame comparisons, 3 installation types, 24 features and help pages, automatic recaps, 3 cube faces, 12 lessons, review, recovery and input'
  )
}
loaded
  .then(async () => {
    startPreview()
    if (new URLSearchParams(location.search).has('test')) {
      document.title = await checkSetup()
      $('result').textContent = document.title
      document.body.prepend($('result'))
    }
  })
  .catch((e) => {
    document.title = 'FAIL ' + e.message
    $('result').textContent = e.stack
    console.error(e)
  })
