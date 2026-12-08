// Render tablet.html to a transparent 512x512 PNG. Usage: node render.cjs <playwright module dir> <html> <out.png>
const { chromium } = require(process.argv[2])
;(async () => {
  const browser = await chromium.launch({ channel: 'msedge' })
  const page = await browser.newPage({ viewport: { width: 512, height: 512 } })
  await page.goto('file:///' + process.argv[3].replace(/\\/g, '/'))
  await page.screenshot({ path: process.argv[4], omitBackground: true })
  await browser.close()
})()
