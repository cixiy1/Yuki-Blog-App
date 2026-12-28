// 只在设备内处理该周的登记和内置空表。脚本不读取存储或上传数据。
self.onmessage = ({ data }) => {
  try {
    importScripts('./engine.js')
    const engine = self.attendanceEngine
    const configured = JSON.parse(engine.configure(JSON.stringify(data.meta)))
    if (configured.error) throw new Error()
    const bytes = engine.excel(data.book, data.week, data.template)
    self.postMessage({ bytes }, [bytes.buffer])
  } catch {
    self.postMessage({ error: true })
  }
}
