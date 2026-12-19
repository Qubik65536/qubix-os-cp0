// Exercise the complete first-boot sketches in the browser with ?test.
function checkSetup() {
  const check = (v, msg) => {
    if (!v) throw Error(msg)
  }
  const enter = (d, ...keys) => keys.forEach((k) => act(d, k))
  const last = (d) => {
    d.row = fields(d).length - 1
    act(d, 'Enter')
  }
  function section(d, k) {
    check(d.view === k, k + ' expected, saw ' + d.view)
    paint(d, $('lcd'))
  }
  for (const flow of [0, 1, 2])
    for (const source of [0, 1, 2]) {
      const d = fresh(flow, source)
      check(d.view === ['card', 'start', 'library'][flow], 'launcher before OS')
      if (flow === 1) act(d, 'Enter')
      if (flow === 2) enter(d, 'Enter', 'Enter')
      check(d.view === 'card' && d.stop === 0, 'Home first')
      act(d, 'Enter')
      enter(d, 'c', 'c', 'c', 'Tab')
      check(d.seen.has(0) && d.view === 'card', 'first exercise')
      act(d, 'look')
      check(fields(d).length === 3 && !fields(d).some((r) => r.title === 'Input'), 'both inputs')
      enter(d, 'c', 'Enter', 'c', 'Enter', 'Enter')
      check(d.theme && !d.sounds && d.view === 'card', 'preferences and return')
      act(d, 'finish')
      if (source) {
        check(d.view === 'home' && steps(d).length === 0, 'Linux already configured')
        openStep(d, 'account')
        check(d.view === 'home', 'no account changes')
      } else {
        section(d, 'zone')
        last(d)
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
      check(d.view === 'home', 'home')
      enter(d, 'tour', 'finish')
      check(d.view === 'home', 'tour replay cannot configure Linux')
      enter(d, 'guide', 'skip')
      check(d.view === 'home', 'replay')
      act(d, 'Enter')
      check(d.view === 'look' && steps(d).length === 0, 'preferences after setup')
    }
  for (const flow of [0, 1, 2]) {
    const tour = fresh(flow, 0)
    const run = (indices) => {
      for (const i of indices) {
        check(tour.view === 'card' && tour.stop === i, 'wrong stop ' + i)
        act(tour, 'Enter')
        enter(tour, ...stops[i].keys, 'Tab')
      }
    }
    if (flow === 2) {
      for (let group = 0; group < groups.length; group++) {
        enter(tour, 'Enter', 'Enter')
        run(allStops.slice(group * 3, group * 3 + 3))
        check(tour.view === 'library', 'return to topics')
        act(tour, 'c')
      }
      act(tour, 'Escape')
    } else {
      if (flow === 1) act(tour, 'Enter')
      run(flow === 1 ? highlights : allStops)
    }
    check(tour.view === 'end' && tour.seen.size === (flow === 1 ? 4 : 18), 'tour summary')
    act(tour, 'Enter')
    check(tour.view === 'zone', 'OS setup follows tour')
    const skip = fresh(flow, 0)
    act(skip, 'Escape')
    if (flow !== 1) act(skip, 'Enter')
    check(skip.view === 'zone', 'skipping tour preserves OS setup')
  }
  const d = fresh(0, 0)
  for (let i = 0; i < stops.length; i++) {
    d.browsing = true
    openStop(d, i)
    paint(d, $('lcd'))
    act(d, 'Enter')
    for (const k of stopOf(d).keys) {
      act(d, k)
      paint(d, $('lcd'))
    }
    check(d.seen.has(i), 'example ' + i)
    if (stopOf(d).id === 'input') check(d.trial.typed === 'Hello 世界!' && !d.trial.cn, 'bilingual text')
    if (stopOf(d).id === 'store') check(d.trial.tab === 2 && d.trial.typed === 'n42', 'Store tabs and code')
  }
  openStop(d, 4, true)
  enter(d, 'Ctrl+Space', 'n', 'i', 'h', 'a', 'o', 'Ctrl+Space')
  check(d.trial.cn && d.trial.spell === 'nihao' && d.error, 'pending composition')
  enter(d, '1', 'Ctrl+Space', 'B')
  check(d.trial.typed === 'Hello 你好B', 'keep text')
  for (const i of [3, 6]) {
    openStop(d, i, true)
    enter(d, 'Space', 'Ctrl+Space', ...'nihao', '1', 'Ctrl+Space', 'B')
    check(d.trial.typed === '你好B', 'both inputs in Search and Store')
  }
  const draft = fresh(1, 0)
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
  d.zone = 30
  d.row = 1
  act(d, 'c')
  check(values(d).zone.endsWith('+30m'), 'seasonal offset')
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
  check(d.network === 'Ethernet / manual', 'static network')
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
  const r = fresh(1, 0)
  act(r, 'finish')
  scenario(r, 'restart')
  enter(r, 'Enter', 'Enter')
  simulateApply(r)
  act(r, 'Enter')
  check(r.error && r.view === 'restart', 'restart failed')
  act(r, 'Enter')
  check(r.view === 'home', 'restart retry')
  $('choices').children[0].click()
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
  check(current().view === 'demo', 'browser Enter')
  $('pad').querySelector('button').click()
  check(current().trial.pos === 1, 'onscreen key')
  $('choices').children[1].click()
  check(current().view === 'start', 'independent sessions')
  resetAll()
  return 'PASS · 9 setup paths, 18 features, 12 lessons, review, recovery and input'
}
loaded
  .then(() => {
    startPreview()
    if (new URLSearchParams(location.search).has('test')) {
      document.title = checkSetup()
      $('result').textContent = document.title
      document.body.prepend($('result'))
    }
  })
  .catch((e) => {
    document.title = 'FAIL ' + e.message
    $('result').textContent = e.stack
    console.error(e)
  })
