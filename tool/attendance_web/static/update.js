// 独立路径不会命中旧版「忽略查询参数」的离线缓存。不注销服务或清除任何本机记录。
async function updateApp() {
  if (!('serviceWorker' in navigator)) return
  const registration = await navigator.serviceWorker.getRegistration('./')
  if (!registration) return
  await registration.update()
  const next = registration.installing || registration.waiting || registration.active
  if (!next) throw new Error()
  await new Promise((resolve, reject) => {
    const check = () => {
      if (next.state === 'activated') resolve()
      else if (next.state === 'redundant') reject()
    }
    next.addEventListener('statechange', check)
    check()
  })
}

const timeout = new Promise((_, reject) => setTimeout(reject, 18000))
Promise.race([updateApp(), timeout]).then(
  () => location.replace('./'),
  () => {
    document.querySelector('[role=status]').textContent =
      '暂时无法确认更新，请联网后刷新本页。可先返回考勤，本机记录会保留。'
  },
)
