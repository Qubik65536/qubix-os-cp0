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
    if (d.view === 'list') {
      d.row = steps(d).indexOf(k)
      act(d, 'Enter')
    }
    check(d.view === k, k + ' expected, saw ' + d.view)
    paint(d, $('lcd'))
  }
  for (const flow of [0, 1, 2])
    for (const source of [0, 1, 2]) {
      const d = fresh(flow, source)
      act(d, 'Enter')
      check(d.view === (flow === 0 ? 'guide' : flow === 1 && !source ? 'zone' : 'list'), 'entry order')
      if (flow === 0) act(d, 'skip')
      if (source) {
        check(!systemSteps.some((k) => steps(d).includes(k)), 'system step exposed')
        openStep(d, 'account')
        check(d.view !== 'account', 'account opened on existing system')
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
      }
      section(d, 'look')
      enter(d, 'c', 'Enter', 'c', 'Enter', 'c', 'Enter', 'Enter')
      section(d, 'review')
      last(d)
      check(d.view === 'confirm' && d.theme && d.language && !d.sounds, 'review choices')
      enter(d, 'Escape', 'Enter', 'Enter')
      check(d.view === 'applying', 'apply')
      simulateApply(d)
      if (!source) {
        check(d.view === 'restart', 'restart')
        act(d, 'Enter')
      }
      check(d.view === 'home', 'home')
      enter(d, 'guide', 'skip')
      check(d.view === 'home', 'replay')
      act(d, 'Enter')
      check(d.view === 'look' && steps(d).length === 3, 'preferences after setup')
    }
  const d = fresh(0, 0)
  enter(d, 'Enter', 'reference', 'x', 'Escape', 'x')
  check(d.error && d.part === 0, 'incorrect key')
  for (let i = 0; i < lessons.length; i++) {
    check(d.lesson === i, 'lesson ' + i)
    enter(d, ...target(d))
    paint(d, $('lcd'))
    act(d, 'Enter')
  }
  check(d.complete && d.view === 'zone', 'finished guide')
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
  scenario(r, 'restart')
  enter(r, 'Enter', 'Enter')
  simulateApply(r)
  act(r, 'Enter')
  check(r.error && r.view === 'restart', 'restart failed')
  act(r, 'Enter')
  check(r.view === 'home', 'restart retry')
  $('choices').children[0].click()
  $('lcd').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
  check(current().view === 'guide', 'browser Enter')
  $('actions').querySelector('button').click()
  check(current().part === 1, 'onscreen key')
  $('choices').children[1].click()
  check(current().view === 'start', 'independent sessions')
  resetAll()
  return 'PASS · 9 setup paths, 12 lessons, review, recovery and input'
}
if (new URLSearchParams(location.search).has('test')) {
  try {
    document.title = checkSetup()
  } catch (e) {
    document.title = 'FAIL ' + e.message
    console.error(e)
  }
  $('result').textContent = document.title
  document.body.prepend($('result'))
}
