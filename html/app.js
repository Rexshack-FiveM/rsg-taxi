const root = document.getElementById('taxi')
const S = { labels: {}, classes: [], destinations: [], pickup: '', dest: null, ride: null, cls: 1, quote: null }
let quoteBox = null
let requestButton = null

const t = (key, ...args) => {
  let text = S.labels[key] ?? key
  for (const a of args) text = text.replace('%s', a)
  return text
}

function h(tag, props, ...kids) {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue
    if (k === 'class') el.className = v
    else if (k === 'text') el.textContent = v
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v)
    else el[k] = v
  }
  for (const kid of kids.flat()) if (kid !== null && kid !== undefined && kid !== false) el.append(kid)
  return el
}

async function post(name, data = {}) {
  try {
    const res = await fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(data) })
    return (await res.json()) || {}
  } catch {
    return { ok: false, err: 'err_generic' }
  }
}

const money = n => `$${Number(n || 0).toLocaleString()}`

function toast(key) {
  const screen = root.querySelector('.screen')
  if (!screen) return
  const el = h('div', { class: 'toast', text: t(key) })
  screen.append(el)
  setTimeout(() => el.remove(), 2400)
}

function header() {
  return h('div', { class: 'head' }, h('div', { class: 'logo', text: '🚕' }), h('h2', { text: t('title') }),
    h('button', { class: 'btn small', text: '✕', title: t('close'), ariaLabel: t('close'), onclick: () => post('close') }))
}

function field(label, value) {
  return h('div', { class: 'field' }, h('div', { class: 'sub', text: label }), h('div', { class: value ? 'val' : 'val empty', text: value || t('not_set') }))
}

function updateQuote() {
  if (!quoteBox) return
  quoteBox.replaceChildren()
  quoteBox.className = 'quote'
  const q = S.quote
  if (!S.dest) {
    quoteBox.hidden = true
  } else if (!q) {
    quoteBox.hidden = true
  } else if (!q.ok) {
    quoteBox.hidden = false
    quoteBox.className = 'quote err'
    quoteBox.append(h('span', { text: t(q.err) }))
  } else {
    quoteBox.hidden = false
    quoteBox.append(h('span', { text: `${t('distance')}: ${Number(q.km).toFixed(1)} ${t('km_unit')}` }), h('span', { text: `${t('fare')}: ${money(q.fare)}` }))
  }
  if (requestButton) requestButton.disabled = !(S.quote && S.quote.ok)
}

async function refreshQuote() {
  S.quote = S.dest && !S.ride ? await post('quote', { class: S.cls }) : null
  updateQuote()
}

async function chooseDestination(name, data) {
  const r = await post(name, data)
  if (!r.ok) return toast(r.err || 'err_generic')
  S.dest = r.dest
  draw()
  refreshQuote()
}

function drawBooking(body) {
  body.append(field(t('pickup'), S.pickup), field(t('destination'), S.dest && S.dest.label))
  body.append(
    h('button', { class: 'btn primary', text: `🗺 ${t('pick_on_map')}`, onclick: () => post('pickMap') }),
    h('button', { class: 'btn', text: `📍 ${t('use_waypoint')}`, onclick: () => chooseDestination('waypoint') }))
  if (S.destinations.length) {
    body.append(h('h3', { text: t('popular') }),
      h('div', { class: 'list' }, S.destinations.map((label, i) => h('div', { class: 'row', text: label, onclick: () => chooseDestination('preset', { index: i + 1 }) }))))
  }
  body.append(h('h3', { text: t('ride_type') }),
    h('div', { class: 'tabs' }, S.classes.map((c, i) => h('button', {
      class: i + 1 === S.cls ? 'btn on' : 'btn', text: c.label, onclick: () => { S.cls = i + 1; draw(); refreshQuote() },
    }))))
  quoteBox = h('div', { class: 'quote', hidden: true })
  requestButton = h('button', { class: 'btn green', text: `🚕 ${t('request_taxi')}`, disabled: true, onclick: async () => {
    requestButton.disabled = true
    const r = await post('request', { class: S.cls })
    if (!r.ok) { toast(r.err || 'err_generic'); updateQuote() }
  } })
  body.append(quoteBox, requestButton)
}

function drawActive(body) {
  const key = { pickup: 'status_pickup', waiting: 'status_waiting', trip: 'status_trip', offer: 'status_offer', driver: 'status_driver', driver_here: 'status_driver_here' }[S.ride.state] || 'status_pickup'
  body.append(h('div', { class: 'status' }, h('div', { class: 'big', text: '🚕' }), h('div', { class: 'text', text: t(key) })),
    field(t('destination'), S.ride.label), field(t('fare'), money(S.ride.fare)),
    h('div', { style: 'height:8px' }),
    h('button', { class: 'btn red', text: t('cancel_ride'), onclick: () => post('cancel') }))
}

function draw() {
  quoteBox = requestButton = null
  const body = h('div', { class: 'body' })
  root.replaceChildren(h('div', { class: 'screen' }, header(), body))
  if (S.ride) drawActive(body)
  else drawBooking(body)
  updateQuote()
}

window.addEventListener('message', ({ data }) => {
  switch (data.action) {
    case 'open':
      Object.assign(S, { labels: data.labels, classes: data.classes, destinations: data.destinations, pickup: data.pickup, dest: data.dest || null, ride: data.ride || null, cls: Math.min(S.cls, data.classes.length) || 1, quote: null })
      root.hidden = false
      draw()
      refreshQuote()
      break
    case 'hide':
      root.hidden = true
      break
  }
})

window.addEventListener('keydown', e => { if (e.key === 'Escape' && !root.hidden) post('close') })
