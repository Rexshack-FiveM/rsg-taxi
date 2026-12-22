// The driver's meter. Shows whatever the server says about the running fare. Wrapped so its h and draw do not replace app.js's.
;(() => {
  const root = document.getElementById('meter')

  function h(tag, cls, ...kids) {
    const el = document.createElement(tag)
    if (cls) el.className = cls
    el.append(...kids)
    return el
  }
  const money = (n) => '$' + Number(n || 0).toLocaleString('en-US')
  const row = (cls, label, value) => h('div', 'mrow ' + cls, h('span', '', label), h('b', '', value))

  function draw(d) {
    const t = d.text
    const parts = [h('h1', '', t.title), h('div', 'mstatus', t.status)]
    if (d.stage !== 'wait') {
      const share = d.tipStart > 0 ? d.tip / d.tipStart : 0
      const low = share < 0.5 ? ' low' : ''
      const fill = h('i', '')
      fill.style.width = Math.round(share * 100) + '%'
      parts.push(row('big', t.fare, money(d.fare)))
      if (d.tipStart > 0) parts.push(row(low.trim(), t.tip, money(d.tip)), h('div', 'bar' + low, fill)) // phone bookings have no tip
    }
    parts.push(h('div', 'foot', row('', t.done, String(d.done)), row('', t.total, money(d.total))))
    root.className = ['right', 'left', 'top-left', 'top'].includes(d.position) ? d.position : 'right'
    root.replaceChildren(...parts)
  }

  window.addEventListener('message', ({ data }) => {
    if (data.action === 'meterHide') root.hidden = true
    if (data.action === 'meter') { draw(data); root.hidden = false }
  })
})()
