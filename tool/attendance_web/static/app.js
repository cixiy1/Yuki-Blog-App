'use strict'

// 系统选择器接触的文件只在当前 Web App 内解析。没有账号或上传接口。
const $ = (sel) => document.querySelector(sel)
const app = $('#app'),
  sheet = $('#sheet'),
  notice = $('#notice')
const engine = window.attendanceEngine
const key = 'attendance:software2615:v1'
const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
const standalone = navigator.standalone || matchMedia('(display-mode: standalone)').matches
const onApple =
  /iPhone|iPad|iPod/.test(navigator.userAgent) ||
  (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日']
const labels = { leave: '请假', absent: '旷课', late: '迟到', early: '早退' }
const paths = {
  users: 'M4 4h16v16H4z M8 2v4 M16 2v4 M9.5 11a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0 M8 17q4-5 8 0',
  help: 'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0 M9 9a3 3 0 1 1 4 2.8Q12 12.2 12 14 M12 17h.01',
  left: 'M15 6l-6 6 6 6',
  right: 'M9 6l6 6-6 6',
  down: 'M6 9l6 6 6-6',
  plus: 'M5 12h14 M12 5v14',
  sheet: 'M3 4h18v16H3z M3 9h18 M3 14h18 M10 9v11',
  lock: 'M5 10h14v11H5z M8 10V7a4 4 0 0 1 8 0v3 M12 14v3',
  calendar: 'M4 5h16v16H4z M8 3v4 M16 3v4 M4 10h16 M9 15l2 2 4-4',
  download: 'M12 3v12 M7 10l5 5 5-5 M4 15v5h16v-5',
  share: 'M12 15V3 M7 8l5-5 5 5 M7 11H4v10h16V11h-3',
  trash: 'M4 6h16 M6 6l1 15h10l1-15 M9 6V3h6v3 M10 10v7 M14 10v7',
  check: 'M5 12l5 5L20 6',
  close: 'M6 6l12 12 M18 6L6 18',
}
const icon = (name) => `<svg aria-hidden="true" viewBox="0 0 24 24"><path d="${paths[name]}"/></svg>`
const esc = (value) =>
  String(value).replace(
    /[&<>"']/g,
    (c) =>
      ({
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#39;',
      })[c],
  )
const dateText = (iso) => [Number(iso.slice(5, 7)), Number(iso.slice(8, 10))].join('/')
const dayText = (iso) => `${iso.slice(5, 7)}.${iso.slice(8, 10)}`
const btn = (act, text, classes = '', extra = '') =>
  `<button type="button" data-act="${act}" class="${classes}" ${extra}>${text}</button>`
const flag = (yes) => `aria-pressed="${Boolean(yes)}"`
const foot = (html) => `<footer><div class="foot-inner">${html}</div></footer>`
const nav = (title, right = '') => `<header class="nav">${btn('back', icon('left') + '返回', 'plain')}
  <h1>${title}</h1>${right || '<span></span>'}</header>`
const buttonFile = (
  id,
  text,
  accept,
) => `<label tabindex="0" role="button" for="${id}" class="button wide secondary">
  ${icon('users')}${text}</label><input type="file" id="${id}" hidden accept="${accept}">`
const readNames = (text) =>
  text
    .split(/[、,，\n]+/)
    .map((n) => n.trim())
    .filter(Boolean)
const rosterNames = () =>
  $('#roster')
    .value.split(/\r?\n/)
    .map((n) => n.trim())
    .filter(Boolean)
let cal,
  config,
  template,
  raw,
  week,
  report,
  page = 'home',
  edit,
  exportJob,
  localBackup
let timer,
  picker,
  dirty = false,
  offlineReady = false,
  offlineFailed = false,
  changing = false

function unwrap(value) {
  const result = JSON.parse(value)
  if (result.error) throw new Error(result.error)
  return result.data
}
function toast(text) {
  clearTimeout(timer)
  notice.textContent = text
  notice.hidden = false
  timer = setTimeout(() => {
    notice.hidden = true
  }, 3600)
}
function fatal(message) {
  app.innerHTML = `<main class="loading"><h1>暂时无法打开考勤</h1><p>${esc(message)}</p>
    ${btn('retry', '重新读取', 'primary')}</main>`
}
function reloadBook() {
  const stored = localStorage.getItem(key)
  if (stored === '') throw new Error('读取失败')
  const r = unwrap(engine.report(stored ?? '', week))
  report = r
  raw = stored ?? ''
}
function save(change) {
  const value = unwrap(engine.change(raw, JSON.stringify(change)))
  return commit(value)
}
function commit(value) {
  const next = unwrap(engine.report(value, week))
  try {
    if ((localStorage.getItem(key) ?? '') !== raw) {
      toast('另一窗口已更新记录，请先返回并核对最新内容')
      return false
    }
    localStorage.setItem(key, value)
  } catch {
    toast('设备未能保存。请检查浏览器的网站存储设置或可用空间。')
    return false
  }
  raw = value
  report = next
  dirty = false
  return true
}
function move(target) {
  if ((localStorage.getItem(key) ?? '') !== raw) {
    render('home')
    return toast('本机记录已更新，请重新选择')
  }
  history.pushState({ attendance: target }, '', '')
  render(target)
}
function back() {
  if (dirty && !confirm('放弃尚未保存的修改？')) return
  dirty = false
  history.back()
}
function render(target) {
  notice.hidden = true
  page = target
  dirty = false
  cancelExport()
  if (sheet.open) sheet.close()
  try {
    if (target === 'home') syncCalendar()
    // move 已核对本机版本。预览沿用首页的周报，不重复解析整学期。
    if (target !== 'preview') reloadBook()
  } catch {
    return fatal('无法读取本机记录。为保护已有数据，已停止写入。请退出无痕浏览或检查网站数据权限。')
  }
  switch (target) {
    case 'home':
      home()
      break
    case 'edit':
      editor()
      break
    case 'roster':
      roster()
      break
    case 'preview':
      preview()
      break
    case 'help':
      help()
      break
  }
  window.scrollTo(0, 0)
}
function home() {
  const dates = report.dates
  const entries = dates
    .map((date, i) => {
      const records = report.entries.filter((e) => e.date === date)
      if (!records.length) return ''
      const rows = records
        .map((e) =>
          btn(
            'record',
            `
      <span class="tag ${e.kind}">${config.kinds[e.kind]}</span>
      <span class="grow">${esc(e.name)}<small>第 ${esc(e.periodText)} 节，共 ${e.periods.length} 节</small></span>
      ${icon('right')}`,
            'record',
            `data-index="${e.index}"`,
          ),
        )
        .join('')
      return `<section class="panel records"><h3 class="day-title">${dayText(date)}　${weekdays[i]}
      <small>${records.length} 条</small></h3>${rows}</section>`
    })
    .join('')
  const empty = `<div class="panel empty"><div class="glyph">${icon('calendar')}</div>
    <h2>本周还没有记录</h2>
    <p class="muted">${report.roster.length ? '可从名单选择同学，或直接填写姓名。' : '可直接登记，或先导入全班姓名。'}</p>
    ${report.roster.length ? '' : btn('roster', '导入花名册', 'soft')}</div>`
  const isCurrent = config.inTerm && week === config.currentWeek
  app.innerHTML = `<header class="bar">
    <div class="brand"><small>${esc(config.className)}</small><h1>班级考勤</h1></div>
    <div class="row">${btn('roster', icon('users') + '花名册', 'roster soft')}
    ${btn('help', icon('help'), 'icon', 'aria-label="使用帮助与备份"')}</div>
    </header>
    <main><section class="week" aria-label="选择教学周">
      ${btn('prev', icon('left'), 'icon', 'aria-label="上一周" ' + (week <= 1 ? 'disabled' : ''))}
      ${btn('pick-week', `<span>第 ${week} 周 ${icon('down')}</span><small>${dateText(dates[0])} – ${dateText(dates[6])}${isCurrent ? ' · 本周' : ''}</small>`, 'chooser')}
      ${btn('next', icon('right'), 'icon', 'aria-label="下一周" ' + (week >= config.totalWeeks ? 'disabled' : ''))}
    </section>
    <section class="summary" aria-label="本周统计">
      <div class="between"><strong>本周统计</strong><span>${report.students} 人 · 导出 ${report.rows.length} 行</span></div>
      <div class="metrics">${Object.entries(labels)
        .map(
          ([key, label]) => `<div class="metric"><b>${report.totals[key]}<em>节</em></b>${label}</div>`,
        )
        .join('')}</div>
    </section>
    <div class="head"><h2>登记记录</h2>
      ${!isCurrent && config.inTerm ? btn('today', '回到本周', 'plain return') : `<small>共 ${report.periods} 节</small>`}
    </div>${entries || empty}
    ${onApple && !standalone ? `<div class="hint">${icon('share')}<span>建议先在 Safari 里点「分享」→「添加到主屏幕」，再从桌面图标打开并录入。不同入口可能各自保存数据。</span></div>` : ''}
    <p class="privacy">${icon('lock')}名单和记录只存此设备，请定期备份。</p>
    </main>${foot(btn('preview', icon('sheet') + '预览导出', 'secondary') + btn('new', icon('plus') + '登记考勤', 'primary'))}`
}

function dialog(title, html, right = '') {
  sheet.innerHTML = `<div class="sticky"><div class="head">
    <h2 id="sheet-title">${title}</h2>${right || btn('close', icon('close'), 'icon', 'aria-label="关闭"')}
    </div></div>${html}`
  sheet.showModal()
  sheet.scrollTop = 0
}
function pickWeek() {
  const html = Array.from({ length: config.totalWeeks }, (_, i) => {
    const date = new Date(cal.meta.week1Monday + 'T12:00:00')
    date.setDate(date.getDate() + i * 7)
    return btn(
      'choose-week',
      `第 ${i + 1} 周<small>${date.getMonth() + 1}/${date.getDate()}</small>`,
      '',
      `data-week="${i + 1}" ${flag(i + 1 === week)}`,
    )
  }).join('')
  dialog('选择周次', `<div class="options weeks">${html}</div>`)
}
function setWeek(w) {
  week = Math.min(config.totalWeeks, Math.max(1, w))
  render('home')
}

// 从后台回到本周首页时更新日期。保留主动翻看的历史周和未保存的草稿。
function syncCalendar() {
  const next = unwrap(engine.configure(JSON.stringify(cal.meta)))
  if (config.today === next.today) return false
  if (week === config.currentWeek) week = next.currentWeek
  config = next
  return true
}
function refreshDate() {
  if (!config || document.hidden || page !== 'home' || sheet.open) return
  if (syncCalendar()) render('home')
}
function roster() {
  app.innerHTML =
    nav('花名册') +
    `<main>
    ${buttonFile('file-roster', '从 Excel 导入', '.xlsx,' + mime)}
    <p class="note">读取第一张可见表中的「姓名」列，不读取学号。也可直接粘贴，每行一个姓名。</p>
    <div class="field-title head"><label for="roster">学生姓名</label>
      ${btn('clear-roster', '清空草稿', 'plain danger')}</div>
    <textarea id="roster" class="roster-text" autocorrect="off" autocomplete="off" spellcheck="false" placeholder="每行一个姓名">${esc(report.roster.join('\n'))}</textarea>
    <p class="note">核对后保存，替换本机名单。已有的考勤记录会保留。</p></main>` +
    foot(btn('save-roster', `保存名单（${report.roster.length} 人）`, 'primary'))
}
function rosterChanged() {
  dirty = true
  $('[data-act=save-roster]').textContent = `保存名单（${rosterNames().length} 人）`
}
function saveRoster() {
  const names = rosterNames()
  if (!names.length && report.roster.length && !confirm('清空本机花名册？已登记的记录会保留。')) return
  if (save({ op: 'roster', names })) back()
}

function openEntry(entry) {
  edit = {
    index: entry?.index ?? null,
    names: entry?.name || '',
    date: entry?.date || (report.dates.includes(config.today) ? config.today : report.dates[0]),
    kind: entry?.kind || '',
    periods: new Set(entry?.periods || []),
  }
  move('edit')
}
function editor() {
  const existing = edit.index != null
  const del = existing ? btn('delete', icon('trash'), 'icon danger', 'aria-label="删除记录"') : ''
  const canPick = report.roster.length > 0
  app.innerHTML =
    nav(existing ? '修改考勤' : '登记考勤', del) +
    `<main>
    <div class="field"><div class="field-title"><label for="name">姓名</label>
      ${canPick ? btn('pick-students', icon('users') + '选同学', 'plain') : ''}</div>
      <input id="name" type="text" autocomplete="off" autocorrect="off" spellcheck="false"
        placeholder="${existing ? '输入姓名' : '多人可用顿号分隔'}" value="${esc(edit.names)}"></div>
    <div class="field">
      <div class="field-title">第 ${week} 周<small id="selection-count"></small></div>
      <div class="options days">${report.dates
        .map((d, i) => btn('day', `${weekdays[i]}<small>${dateText(d)}</small>`, '', `data-date="${d}"`))
        .join('')}</div>
    </div>
    <div class="field"><h2 class="field-title">考勤类型</h2>
      <div class="options">${Object.entries(config.kinds)
        .map(([k, name]) => btn('kind', name, '', `data-kind="${k}"`))
        .join('')}</div>
    </div>
    <div class="field"><div class="field-title">节次<small id="chosen"></small></div>
      <div class="options periods">${Array.from({ length: config.maxPeriod }, (_, i) => btn('period', i + 1, '', `data-num="${i + 1}"`)).join('')}
        ${btn('clear-periods', '清空', 'clear')}</div>
    </div>
    <div id="courses"></div>
    <p class="note">节次不连续时自动拆行，重叠时会提示。</p>
    </main>` +
    foot(btn('save', existing ? '保存修改' : '保存登记', 'primary'))
  updateEditor()
}
function updateEditor() {
  $('#selection-count').textContent = readNames(edit.names).length
    ? `已选 ${readNames(edit.names).length} 人`
    : ''
  $('#chosen').textContent = `已选 ${edit.periods.size} 节`
  for (const b of app.querySelectorAll('[data-date],[data-kind],[data-num]')) {
    const { date, kind, num } = b.dataset
    const selected = date ? date === edit.date : kind ? kind === edit.kind : edit.periods.has(+num)
    b.setAttribute('aria-pressed', selected)
  }
  const courses = cal.suggestions[edit.date] || []
  $('#courses').innerHTML = courses.length
    ? `
    <h2 class="field-title">按当天课程选择</h2>
    <div class="quick">${courses
      .map((c, i) =>
        btn(
          'course',
          esc(c.label),
          'choice',
          `data-course="${i}" ${flag(c.periods.every((p) => edit.periods.has(p)))}`,
        ),
      )
      .join('')}</div>
    <p class="note">课表更新于 ${esc(cal.meta.updated.slice(0, 10))}，如有调课请核对节次。</p>`
    : ''
}
function selectPerson() {
  picker = new Set(readNames(edit.names))
  dialog(
    '选择同学',
    `<input type="search" id="search" placeholder="搜索姓名" aria-label="搜索姓名" autocomplete="off">
    <div class="names"></div><div class="between">${btn('close', '取消', 'plain')}
    ${btn('picked', '确定', 'primary')}</div>`,
  )
  renderPeople()
}
function renderPeople() {
  const query = $('#search').value.trim()
  const names = [...new Set([...report.roster, ...readNames(edit.names)])].filter((s) =>
    s.includes(query),
  )
  $('.names').innerHTML =
    names
      .map((name) =>
        btn('person', esc(name), 'choice', `data-name="${esc(name)}" ${flag(picker.has(name))}`),
      )
      .join('') || '<p class="note">没有匹配</p>'
  $('[data-act=picked]').textContent = `确定（${picker.size} 人）`
}
function setNames() {
  edit.names = [...picker].join('、')
  $('#name').value = edit.names
  sheet.close()
  dirty = true
  updateEditor()
}
function saveEntry() {
  edit.names = $('#name').value
  const names = readNames(edit.names)
  if (!names.length) {
    $('#name').focus()
    return toast('请填写或选择姓名')
  }
  if (!edit.kind) return toast('请选择考勤类型')
  if (!edit.periods.size) return toast('请至少选择一节课')
  if (
    save({
      op: 'save',
      index: edit.index,
      names,
      date: edit.date,
      kind: edit.kind,
      periods: [...edit.periods],
    })
  )
    back()
}
function removeEntry() {
  const old = report.entries.find((e) => e.index === edit.index)
  if (
    old &&
    confirm(
      `删除 ${old.name} ${dateText(old.date)} 第 ${old.periodText} 节的${config.kinds[old.kind]}记录？`,
    ) &&
    save({ op: 'delete', index: old.index })
  )
    back()
}
function shareable(file) {
  try {
    return !!file && !!navigator.share && (!navigator.canShare || navigator.canShare({ files: [file] }))
  } catch {
    return false
  }
}
function download(file) {
  const a = document.createElement('a')
  const url = URL.createObjectURL(file)
  a.href = url
  a.download = file.name
  document.body.append(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 60000)
  toast('已请求下载，请在浏览器的下载列表或「文件」中查看')
}
async function shareFile(file) {
  if (!shareable(file)) return toast('此浏览器不支持分享文件，请点「下载 Excel」')
  try {
    await navigator.share({ files: [file] })
  } catch (error) {
    if (error?.name !== 'AbortError') toast('未能打开分享面板，请点「下载 Excel」')
  }
}

// 文件只属于发起导出的那一次预览。返回、切周、重试都停止旧任务。
function cancelExport() {
  const job = exportJob
  exportJob = null
  if (!job) return
  clearTimeout(job.timer)
  job.worker?.terminate()
  job.controller?.abort()
  if (job.url) URL.revokeObjectURL(job.url)
}

function exportFailed(job, message, compatible = true) {
  if (exportJob !== job) return
  cancelExport()
  $('#export-status').textContent = message + ' 本机记录已保留。'
  if ($('#export-status').getBoundingClientRect().bottom > $('footer').getBoundingClientRect().top) {
    toast(message)
  }
  $('.foot-inner').innerHTML =
    (compatible ? btn('compatible-export', '兼容导出', 'secondary') : '') +
    btn('retry-export', '重试生成', 'primary')
}

// 使用浏览器原生下载链接。某些内置浏览器只有 Blob，没有 File 或文件分享。
function fileOrBlob(parts, name, type) {
  try {
    return new File(parts, name, { type })
  } catch {
    const blob = new Blob(parts, { type })
    blob.name = name
    return blob
  }
}

function exportReady(job, bytes) {
  if (exportJob !== job) return
  clearTimeout(job.timer)
  job.worker?.terminate()
  try {
    if (!(bytes instanceof Uint8Array) || bytes[0] !== 80 || bytes[1] !== 75) throw new Error()
    job.file = fileOrBlob([bytes], report.fileName, mime)
    const share = typeof File === 'function' && job.file instanceof File && shareable(job.file)
    job.url = URL.createObjectURL(job.file)
    $('.foot-inner').innerHTML =
      `<a data-act="download" class="button ${share ? 'secondary' : 'primary'}" href="${esc(job.url)}" download="${esc(report.fileName)}">${icon('download')}下载 Excel</a>` +
      (share ? btn('share', icon('share') + '分享 Excel', 'primary') : '')
    const hint = share && onApple ? '分享后选「存储到文件」。' : '下载后请查看浏览器下载列表。'
    $('#export-status').innerHTML =
      `${hint}也可<a target="_blank" rel="noopener" href="${esc(job.url)}">打开文件</a>。`
  } catch {
    exportFailed(job, '浏览器未能创建 Excel 文件，请重试。')
  }
}

function prepareExport(compatible = false) {
  cancelExport()
  const job = (exportJob = {})
  $('#export-status').textContent = '正在用学校模板生成 Excel…'
  $('.foot-inner').innerHTML = btn('', '正在生成 Excel…', 'primary', 'disabled')
  job.timer = setTimeout(() => {
    exportFailed(
      job,
      template ? '生成时间过长，可试用兼容导出。' : '未能读取学校模板，请联网重试。',
      !!template,
    )
  }, 10000)
  // 先把表格交给浏览器绘制。模板请求、文件构造、分享能力检测均与预览解耦。
  requestAnimationFrame(async () => {
    if (exportJob !== job) return
    if (!template) {
      try {
        if (typeof AbortController !== 'undefined') job.controller = new AbortController()
        const response = await fetch('./attendance-template.xlsx', {
          signal: job.controller?.signal,
          integrity: '__TEMPLATE_HASH__',
        })
        if (!response.ok) throw new Error()
        const bytes = new Uint8Array(await response.arrayBuffer())
        if (exportJob !== job) return
        if (bytes[0] !== 80 || bytes[1] !== 75) throw new Error()
        template = bytes
      } catch {
        return exportFailed(job, '未能读取学校模板，请联网重试。', false)
      }
    }
    const book = JSON.stringify({ roster: [], entries: report.entries })
    if (!compatible && typeof Worker === 'function') {
      try {
        job.worker = new Worker('./excel-worker.js')
        const failed = () => exportFailed(job, '后台生成未完成，可试用兼容导出。')
        job.worker.onerror = job.worker.onmessageerror = failed
        job.worker.onmessage = ({ data }) => (data?.bytes ? exportReady(job, data.bytes) : failed())
        job.worker.postMessage({ book, week, meta: cal.meta, template })
        return
      } catch {
        job.worker?.terminate()
      }
    }
    // 显式兼容模式，或 WebView 未提供 Worker。保留首次绘制和原生点击手势。
    setTimeout(() => {
      if (exportJob !== job) return
      try {
        exportReady(job, engine.excel(book, week, template))
      } catch {
        exportFailed(job, '未能生成 Excel，请重试。', false)
      }
    }, 0)
  })
}

function preview() {
  const multiDay = report.rows.some((r) => r.multiDay)
  const table = `<div class="panel preview"><table class="${multiDay ? 'multi-day' : ''}">
    <thead><tr><th>姓名</th><th>日期</th><th>节序</th><th>类型</th><th>节数</th></tr></thead>
    <tbody>${
      report.rows.length
        ? report.rows
            .map(
              (r) => `<tr><td>${esc(r.name)}</td>
      <td>${r.multiDay ? '<small class="dates">' + esc(r.multiDay) + '</small>' : dayText(r.day) + '<small>' + weekdays[report.dates.indexOf(r.day)] + '</small>'}</td>
      <td>${esc(r.periods)}</td><td>${config.kinds[r.kind]}</td><td>${r.count}</td></tr>`,
            )
            .join('')
        : '<tr><td colspan="5">本周没有登记，将导出带周序的空白考勤表。</td></tr>'
    }
    </tbody></table></div>`
  app.innerHTML =
    nav('导出预览') +
    `<main>
    <p class="filename">${esc(report.fileName)}</p>
    <p class="note">${esc(config.college)}　班主任 ${esc(config.teacher)}</p>
    <h2 class="head">共 ${report.students} 人，${report.rows.length} 行，${report.periods} 节</h2>
    ${table}
    <div id="export-status" class="note" role="status"></div>
    <p class="note">按学校模板填写至 K 列「备注」，请假只写假别。</p>
    </main>` +
    foot('')
  prepareExport()
}

function help() {
  const book = raw ? JSON.parse(raw) : { entries: [], roster: [] }
  const backup = JSON.stringify({ format: key, book })
  const today = new Date()
  const date = `${today.getFullYear()}-${today.getMonth() + 1}-${today.getDate()}`
  localBackup = fileOrBlob([backup], `软件2615考勤备份-${date}.json`, 'application/json')
  app.innerHTML =
    nav('使用帮助与备份') +
    `<main class="help">
    <section class="panel"><h2>登记和导出</h2>
      <ol class="instructions">
        <li>继续使用最初登记的浏览器或主屏幕图标。首次在 iPhone 上使用时，可先从 Safari 添加到主屏幕。</li>
        <li>点「花名册」导入 .xlsx 或粘贴姓名，每行一人。核对后保存。</li>
        <li>在对应周次点「登记考勤」，可选多人和多个节次。点已有记录可修改或删除。</li>
        <li>点「预览导出」核对表格，再点「下载 Excel」。iPhone 也可点「分享 Excel」→「存储到文件」。后台生成超时可点「兼容导出」。</li>
      </ol>
      <p class="note" id="offline">${offlineLabel()}</p>
    </section>
    <section class="panel"><h2>填表规则</h2>
      <p class="note">日期带星期。相同同学、类型和节序的多天记录合写日期，节数按实际天数累计。一天内不连续的节次分行，如「1-4」和「7、8」。</p>
      <p class="note">请假备注只写病假、事假或公假，丧假按事假登记。旷课、迟到和早退填对应节数，备注留空。交表到 K 列「备注」为止。</p>
    </section>
    <section class="panel"><h2>本机备份</h2>
      <p class="note">现有 ${book.roster.length} 个姓名、${book.entries.length} 条登记。数据不会自动同步。请避免无痕浏览，清除网站数据、切换入口或更换手机前，先保存备份。</p>
      <p class="note">备份含真实姓名和各周记录，请仅保存在可信位置。交表用「预览导出」生成的 Excel。</p>
      <div class="quick">${btn('backup', icon('download') + '保存备份', 'soft wide', raw ? '' : 'disabled')}</div>
      ${buttonFile('restore', '从备份恢复', '.json,application/json')}
    </section>
    <p class="note center">软件2615　${esc(cal.version)}　<a href="./update">检查更新</a><br>课表更新于 ${esc(cal.meta.updated)}</p>
    </main>`
}
function offlineLabel() {
  if (offlineFailed) return '此浏览器未能保存离线文件，下次打开请先联网。'
  return offlineReady
    ? '离线文件已备好。断网时可以打开、登记和导出。'
    : '首次打开请保持联网，等待离线文件准备完成。'
}
async function handleFile(input) {
  const file = input.files?.[0]
  if (!file || changing) return
  changing = true
  const originalPage = page
  const restore = input.id === 'restore'
  try {
    if (file.size > 4 * 1024 * 1024) throw new Error('文件过大，请使用 4 MB 以内的文件')
    if (restore) {
      let backup
      try {
        backup = JSON.parse(await file.text())
      } catch {
        throw new Error('无法识别该备份文件')
      }
      if (
        backup?.format !== key ||
        !Array.isArray(backup.book?.roster) ||
        !Array.isArray(backup.book?.entries)
      ) {
        throw new Error('请选择软件2615的考勤备份文件')
      }
      const value = unwrap(engine.restore(JSON.stringify(backup.book)))
      if (page !== originalPage || !input.isConnected) return
      const book = JSON.parse(value)
      if (
        !confirm(
          `备份含 ${book.roster.length} 个姓名、${book.entries.length} 条记录。恢复后将替换本机所有周次的名单和登记。确定恢复？`,
        )
      )
        return
      if (commit(value)) {
        help()
        toast('备份已恢复')
      }
    } else {
      if (!/\.xlsx$/i.test(file.name)) throw new Error('请选择 .xlsx 文件')
      const names = unwrap(engine.roster(new Uint8Array(await file.arrayBuffer())))
      if (page !== originalPage || !input.isConnected) return
      if (dirty && !confirm('用导入的姓名替换当前草稿？')) return
      $('#roster').value = names.join('\n')
      rosterChanged()
      toast(`已读取 ${names.length} 人，请核对后保存名单`)
    }
  } catch (error) {
    if (page === originalPage) toast(error.message || '文件读取失败，原有记录已保留')
  } finally {
    input.value = ''
    changing = false
  }
}

function toggle(set, value) {
  if (set.has(value)) set.delete(value)
  else set.add(value)
}
function act(button) {
  const d = button.dataset
  switch (d.act) {
    case 'retry':
      location.reload()
      return
    case 'back':
      return back()
    case 'prev':
      return setWeek(week - 1)
    case 'next':
      return setWeek(week + 1)
    case 'today':
      return setWeek(config.currentWeek)
    case 'pick-week':
      return pickWeek()
    case 'choose-week':
      return setWeek(+d.week)
    case 'help':
    case 'preview':
    case 'roster':
      return move(d.act)
    case 'new':
      return openEntry()
    case 'record':
      return openEntry(report.entries.find((e) => e.index === +d.index))
    case 'close':
      sheet.close()
      return
    case 'pick-students':
      return selectPerson()
    case 'person':
      if (edit.index != null) {
        picker = new Set([d.name])
        setNames()
        return
      }
      toggle(picker, d.name)
      button.setAttribute('aria-pressed', picker.has(d.name))
      $('[data-act=picked]').textContent = `确定（${picker.size} 人）`
      return
    case 'picked':
      return setNames()
    case 'day':
      edit.date = d.date
      break
    case 'period':
      toggle(edit.periods, +d.num)
      break
    case 'clear-periods':
      edit.periods.clear()
      break
    case 'kind':
      edit.kind = d.kind
      break
    case 'course': {
      const list = cal.suggestions[edit.date][+d.course].periods
      const all = list.every((p) => edit.periods.has(p))
      list.forEach((p) => (all ? edit.periods.delete(p) : edit.periods.add(p)))
      break
    }
    case 'save':
      return saveEntry()
    case 'delete':
      return removeEntry()
    case 'clear-roster':
      $('#roster').value = ''
      rosterChanged()
      return
    case 'save-roster':
      if (!changing) saveRoster()
      return
    case 'share':
      return shareFile(exportJob?.file)
    case 'retry-export':
      return prepareExport()
    case 'compatible-export':
      return prepareExport(true)
    case 'backup':
      return download(localBackup)
    default:
      return
  }
  dirty = true
  updateEditor()
}

document.addEventListener('input', (event) => {
  const el = event.target
  if (el.id === 'name') {
    edit.names = el.value
    dirty = true
    $('#selection-count').textContent = readNames(edit.names).length
      ? `已选 ${readNames(edit.names).length} 人`
      : ''
  }
  if (el.id === 'search') renderPeople()
  if (el.id === 'roster') rosterChanged()
})
document.addEventListener('change', (event) => {
  if (event.target.type === 'file') handleFile(event.target)
})
document.addEventListener('keydown', (event) => {
  if (event.key === 'Enter' && event.target.matches('label[for][role=button]')) {
    event.preventDefault()
    event.target.click()
  }
})
document.addEventListener('click', (event) => {
  const button = event.target.closest('[data-act]')
  if (button && !button.disabled) {
    try {
      act(button)
    } catch (error) {
      toast(error.message || '操作失败，请重试')
    }
  }
})
window.addEventListener('popstate', () => {
  if (!config) return
  if (sheet.open) {
    sheet.close()
    if (page !== 'home') history.pushState({ attendance: page }, '', '')
    return
  }
  if (dirty && !confirm('放弃尚未保存的修改？')) {
    history.pushState({ attendance: page }, '', '')
    return
  }
  render('home')
})
window.addEventListener('storage', (event) => {
  if ((event.key === key || event.key === null) && config) {
    if (page === 'home') render('home')
    else toast('其他窗口已更改记录，请返回后核对')
  }
})
document.addEventListener('visibilitychange', refreshDate)
window.addEventListener('pageshow', refreshDate)

async function start() {
  try {
    const schedule = await fetch('./calendar.json')
    if (!schedule.ok) throw new Error()
    cal = await schedule.json()
    config = unwrap(engine.configure(JSON.stringify(cal.meta)))
    week = config.currentWeek
    history.replaceState({ attendance: 'home' }, '', '')
    render('home')
  } catch {
    fatal('请使用手机浏览器联网打开，检查网络后重试。')
    return
  }
  if ('serviceWorker' in navigator) {
    try {
      const registration = await navigator.serviceWorker.register('./sw.js', {
        scope: './',
        updateViaCache: 'none',
      })
      if (!registration.active) {
        // 首次安装碰到版本不一致时 ready 会一直等待，帮助页应提示联网更新。
        const limit = new Promise((_, reject) => setTimeout(reject, 18000))
        await Promise.race([navigator.serviceWorker.ready, limit])
      }
      offlineReady = true
      if ($('#offline')) $('#offline').textContent = offlineLabel()
    } catch {
      offlineFailed = true
      if ($('#offline')) $('#offline').textContent = offlineLabel()
    }
  } else offlineFailed = true
}
start()
