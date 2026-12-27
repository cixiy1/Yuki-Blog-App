// 在隔离的 WebKit 上下文内使用虚构姓名。见 README 的运行方法。
const { webkit, devices } = require('playwright')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const http = require('node:http')
let url = process.argv[2]
let offline = false
let server
const webRoot = path.resolve(__dirname, '../../build/attendance-web')

// 对本地构建直接切断 HTTP 响应。WebKit 的 setOffline 会先于 Service Worker 阻断导航。
async function serve() {
  const types = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript',
    '.css': 'text/css',
    '.webmanifest': 'application/manifest+json',
    '.png': 'image/png',
    '.json': 'application/json',
    '.xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  }
  const rules = fs.readFileSync(path.join(webRoot, '_headers'), 'utf8').split('\n')
  function headersFor(pathname) {
    const headers = {}
    let applies = false
    for (const line of rules) {
      if (line.startsWith('/')) applies = line === '/*' || line === pathname
      if (!applies || !line.startsWith('  ') || !line.includes(':')) continue
      const name = line.slice(0, line.indexOf(':')).trim()
      const value = line.slice(line.indexOf(':') + 1).trim()
      headers[name] = headers[name] ? headers[name] + ', ' + value : value
    }
    return headers
  }
  server = http.createServer((req, res) => {
    if (offline) return req.socket.destroy()
    const pathname = new URL(req.url, 'http://localhost').pathname
    const name = pathname === '/' ? 'index.html' : pathname.slice(1)
    const type = types[path.extname(name)]
    const file = path.join(webRoot, name)
    if (!type || !/^[\w.-]+$/.test(name) || !fs.existsSync(file)) {
      res.writeHead(404)
      return res.end()
    }
    res.writeHead(200, { ...headersFor(pathname), 'Content-Type': type })
    fs.createReadStream(file).pipe(res)
  })
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve))
  url = 'http://127.0.0.1:' + server.address().port + '/'
}
const out = process.env.CHECK_DIR || fs.mkdtempSync(path.join(os.tmpdir(), 'attendance-web-'))
fs.mkdirSync(out, { recursive: true })
const key = 'attendance:software2615:v1'

async function test(browser) {
  const context = await browser.newContext({
    ...devices['iPhone 13'],
    locale: 'zh-CN',
    timezoneId: 'Asia/Shanghai',
    deviceScaleFactor: 1,
    acceptDownloads: true,
  })
  const page = await context.newPage()
  const issues = []
  const traffic = []
  page.on('pageerror', (e) => issues.push(String(e)))
  page.on('console', (m) => {
    if (m.type() === 'error') issues.push(m.text().slice(0, 160))
  })
  page.on('dialog', (d) => d.accept())
  page.on('request', (r) => traffic.push([r.method(), r.url()]))
  page.setDefaultTimeout(server ? 7000 : 30000)
  const by = (action) => page.locator(`[data-act="${action}"]`)
  const tap = (action) => by(action).first().click()
  const visible = (selector) => page.locator(selector).first().waitFor({ state: 'visible' })
  // WebKit 拍照时会注入空样式表，触发页面 CSP。回归测试直接检查可见区域。
  const layout = async (name) => {
    assert(
      await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),
      name + ' has horizontal overflow',
    )
    assert(
      await page.evaluate(() =>
        Array.from(document.querySelectorAll('footer button')).every((b) => {
          const r = b.getBoundingClientRect()
          return r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight
        }),
      ),
      name + ' has clipped actions',
    )
  }
  const book = () => page.evaluate((k) => JSON.parse(localStorage.getItem(k)), key)
  const chooseWeek = async (w) => {
    await tap('pick-week')
    await page.locator(`[data-week="${w}"]`).click()
    await page.getByText(`第 ${w} 周`, { exact: false }).first().waitFor()
  }
  const saveFile = async (action) => {
    const wait = page.waitForEvent('download')
    await tap(action)
    const download = await wait
    const p = path.join(out, download.suggestedFilename())
    await download.saveAs(p)
    assert(fs.statSync(p).size > 10)
    return p
  }
  const start = async (names, day = '2026-12-21', kind = 'sick') => {
    await tap('new')
    await visible('#name')
    if (names) await page.locator('#name').fill(names)
    await page.locator(`[data-date="${day}"]`).click()
    await page.locator(`[data-kind="${kind}"]`).click()
  }
  const periods = async (list) => {
    for (const n of list) await page.locator(`[data-num="${n}"]`).click()
  }
  const save = async () => {
    await tap('save')
    await visible('.summary')
  }
  const back = async () => {
    await tap('back')
    await visible('.summary')
  }
  try {
    await page.clock.setFixedTime(new Date('2026-12-27T23:59:00+08:00'))
    const first = await page.goto(url, { waitUntil: 'domcontentloaded' })
    assert.equal(first.status(), 200)
    assert.match(first.headers()['cache-control'] || '', /no-transform/)
    assert.match(first.headers()['content-security-policy'] || '', /script-src 'self'/)
    await visible('.summary')
    assert.deepEqual(
      await page.evaluate(() => Array.from(document.scripts, (s) => s.getAttribute('src'))),
      ['./engine.js', './app.js'],
    )
    await page.waitForFunction(() => navigator.serviceWorker?.controller != null)
    assert.match(await by('pick-week').innerText(), /第 17 周/)
    await page.clock.setFixedTime(new Date('2026-12-28T00:01:00+08:00'))
    await page.evaluate(() => window.dispatchEvent(new Event('pageshow')))
    assert.match(await by('pick-week').innerText(), /第 18 周/)
    await layout('empty')
    assert(
      await page.evaluate(
        () =>
          document.querySelector('.hint').getBoundingClientRect().bottom <=
          document.querySelector('footer').getBoundingClientRect().top,
      ),
    )
    await chooseWeek(16)
    await page.clock.setFixedTime(new Date('2026-12-29T11:01:00+08:00'))
    await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')))
    assert.match(await by('pick-week').innerText(), /第 16 周/)
    await start('示例甲、示例乙、示例丙', '2026-12-14', 'personal')
    await periods([2])
    await save()
    assert.equal((await book()).entries.length, 3)
    await tap('preview')
    const fixture = await saveFile('download')
    console.log('Synthetic register and XLSX download:', path.basename(fixture))
    await back()
    await chooseWeek(17)
    await tap('roster')
    await page.locator('#file-roster').setInputFiles(fixture)
    await page.waitForFunction(() => document.querySelector('#roster').value.includes('示例丙'))
    assert.deepEqual((await book()).roster, [])
    await tap('save-roster')
    await visible('.summary')
    assert.deepEqual((await book()).roster, ['示例甲', '示例乙', '示例丙'])
    await start('')
    await tap('pick-students')
    await page.locator('#search').fill('甲')
    await tap('person')
    await tap('picked')
    assert.equal(await page.locator('#name').inputValue(), '示例甲')
    await page.locator('[data-act=course]').filter({ hasText: '1-2节' }).first().click()
    await periods([3, 4, 7, 8])
    await page.evaluate(() => window.scrollTo(0, 0))
    await layout('edit')
    await save()
    await start('示例乙、示例甲')
    await periods([1])
    await tap('save')
    assert.equal((await book()).entries.length, 4)
    assert.match(await page.locator('#notice').innerText(), /已登记/)
    await back()
    await start('示例乙', '2026-12-21', 'personal')
    await periods([1, 2, 3, 4])
    await save()
    await start('示例丙')
    await periods([7, 8])
    await save()
    await start('示例丙', '2026-12-25')
    await periods([1, 2])
    await save()
    await layout('week')
    await tap('preview')
    await visible('table')
    assert.equal(await page.locator('tbody tr').count(), 5)
    assert.match(await page.locator('h2').first().innerText(), /3 人，5 行，14 节/)
    await layout('preview')
    const excel = await saveFile('download')
    assert.equal(path.basename(excel), '软件2615班第17周考勤表.xlsx')
    await back()
    console.log('XLSX roster, multi-selection, conflict check and weekly export OK')
    await tap('help')
    const backup = await saveFile('backup')
    const before = await book()
    const invalid = { format: key, book: { ...before, entries: [...before.entries, before.entries[0]] } }
    await page.locator('#restore').setInputFiles({
      name: 'invalid.json',
      mimeType: 'application/json',
      buffer: Buffer.from(JSON.stringify(invalid)),
    })
    await page.waitForFunction(() => document.querySelector('#notice').textContent.includes('重叠'))
    assert.deepEqual(await book(), before)
    await back()
    const stored = await book()
    await tap('record')
    await tap('delete')
    await visible('.summary')
    assert.equal((await book()).entries.length, 6)
    await page.evaluate((k) => localStorage.removeItem(k), key)
    await page.reload({ waitUntil: 'domcontentloaded' })
    await visible('.summary')
    await tap('help')
    await page.locator('#restore').setInputFiles(backup)
    await page.waitForFunction(() => document.querySelector('#notice').textContent.includes('已恢复'))
    assert.deepEqual(await book(), stored)
    console.log('Delete, independent backup and restore OK')
    await back()
    await page.waitForFunction(() => navigator.serviceWorker?.controller != null)
    if (server) offline = true
    const cached = await page.reload({ waitUntil: 'domcontentloaded' })
    assert.equal(cached.fromServiceWorker(), true)
    await visible('.summary')
    await chooseWeek(17)
    await tap('preview')
    await visible('table')
    const offlineFile = await saveFile('download')
    assert.equal(path.basename(offlineFile), '软件2615班第17周考勤表.xlsx')
    await back()
    await start('示例丁')
    await periods([8])
    await save()
    assert.equal((await book()).entries.length, 8)
    console.log(
      server
        ? 'Offline reload, register and XLSX download OK'
        : 'Live reload, register and XLSX download OK',
    )
    offline = false
    await page.evaluate(() => {
      Object.defineProperty(navigator, 'canShare', { configurable: true, value: () => true })
      Object.defineProperty(navigator, 'share', {
        configurable: true,
        value: async ({ files }) => {
          window.shared = [files[0].name, files[0].type, files[0].size]
        },
      })
    })
    await tap('preview')
    await tap('share')
    const shared = await page.evaluate(() => window.shared)
    assert.equal(shared[0], path.basename(excel))
    assert.ok(shared[1].includes('spreadsheetml.sheet') && shared[2] > 4096)
    console.log('Web Share handoff verified with a stub file receiver')
    await back()
    await page.setViewportSize({ width: 320, height: 568 })
    await page.emulateMedia({ colorScheme: 'dark' })
    await layout('compact')
    await tap('record')
    await layout('compact-editor')
    await page.locator('[data-kind=late]').click()
    await save()
    assert((await book()).entries.some((e) => e.kind === 'late'))
    const other = await context.newPage()
    try {
      await other.goto(url, { waitUntil: 'domcontentloaded' })
      await tap('record')
      await page.locator('[data-kind=early]').click()
      await other.evaluate((k) => {
        const value = JSON.parse(localStorage.getItem(k))
        value.roster.push('示例戊')
        localStorage.setItem(k, JSON.stringify(value))
      }, key)
      await tap('save')
      assert.match(await page.locator('#notice').innerText(), /另一窗口/)
      assert.equal((await book()).roster.at(-1), '示例戊')
      assert.equal(
        (await book()).entries.some((e) => e.kind === 'early'),
        false,
      )
      await back()
    } finally {
      await other.close()
    }
    console.log('Old drafts cannot overwrite changes from another window.')
    await page.setViewportSize({ width: 812, height: 375 })
    await tap('preview')
    await visible('table')
    await layout('landscape')
    await back()
    assert.deepEqual(
      traffic.filter(([method, u]) => method !== 'GET' || !u.startsWith(new URL(url).origin + '/')),
      [],
    )
    assert.deepEqual(issues, [])
    console.log('No unexpected requests, script errors, or width overflow.')
  } catch (e) {
    console.log('Browser errors:', issues.slice(0, 3))
    console.log((await page.locator('body').innerText()).slice(-270))
    await page.screenshot({ path: path.join(out, 'failure.png') })
    throw e
  } finally {
    await context.close()
  }
}

;(async () => {
  const browser = await webkit.launch({ headless: true })
  try {
    if (!url) await serve()
    await test(browser)
  } finally {
    await browser.close()
    if (server) server.close()
  }
})().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
