// Renders a caption as a PNG, since the local ffmpeg has no drawtext.
//   node label.mjs <out.png> <width> <title> <subtitle>
import { chromium } from "@playwright/test";

const [out, width, title, subtitle] = process.argv.slice(2);
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: Number(width), height: 96 } });
await page.setContent(`
  <body style="margin:0;height:96px;background:#111;color:#fff;font-family:-apple-system,Helvetica,sans-serif;
               display:flex;flex-direction:column;justify-content:center;align-items:center">
    <div style="font-size:30px;font-weight:700">${title}</div>
    <div style="font-size:22px;color:#9cf">${subtitle}</div>
  </body>`);
await page.screenshot({ path: out });
await browser.close();
