#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an evidence directory}"
RUNTIME_PLAYWRIGHT="$HOME/.local/share/omgithub-playwright"
if [[ -z "${DISPLAY:-}" && -f "$RUNTIME_PLAYWRIGHT/display" ]]; then
  DISPLAY=":$(<"$RUNTIME_PLAYWRIGHT/display")"
  export DISPLAY
fi

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const runtimeRequire = createRequire(path.join(runtime, 'package.json'));
const { chromium } = runtimeRequire('playwright');
const config = JSON.parse(fs.readFileSync(path.join(runtime, 'linux.json'), 'utf8'));
const url = process.argv[2];
const output = path.resolve(process.argv[3]);
const project = path.resolve(__dirname);
if (!/^https?:\/\//.test(url)) {
  console.error('CAPTURE_URL must be an absolute HTTP(S) URL.');
  process.exit(1);
}
if (output === project || output.startsWith(project + path.sep)) {
  console.error('CAPTURE_DIR must be outside the source project.');
  process.exit(1);
}
fs.mkdirSync(output, { recursive: true });
const temporary = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 });
let browser;
let exitCode = 0;
(async () => {
  try {
    browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(temporary);
    const renderingDefects = [];
    for (const [name, width, height, isMobile] of [
      ['desktop', 1440, 900, false],
      ['mobile', 390, 844, true]
    ]) {
      const context = await browser.newContext({
        viewport: { width, height },
        deviceScaleFactor: isMobile ? 2 : 1,
        isMobile,
        hasTouch: isMobile
      }).catch(temporary);
      const page = await context.newPage().catch(temporary);
      page.setDefaultTimeout(30000);
      const pageErrors = new Set();
      page.on('pageerror', error => pageErrors.add(error.message));
      let response;
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
      } catch (error) {
        throw temporary(error);
      }
      if (!response || !response.ok()) {
        const status = response?.status();
        const retryable = !status || [408, 425, 429, 500, 502, 503, 504].includes(status);
        throw Object.assign(new Error(`Preview navigation returned HTTP ${status ?? 'no response'}: ${url}`), { exitCode: retryable ? 75 : 1 });
      }
      try {
        await page.locator('canvas').waitFor({ state: 'visible', timeout: 30000 });
        await page.waitForFunction(() => {
          const canvas = document.querySelector('canvas');
          return !!canvas && canvas.width > 0 && canvas.height > 0 && document.body.innerText.includes('NUSANTARA');
        }, { timeout: 30000 });
        await page.waitForTimeout(1200);
      } catch (error) {
        throw Object.assign(new Error(`Rendered game not detected in ${name} view: ${error.message}`), { exitCode: 1 });
      }
      const screenshot = path.join(output, `final-${name}.png`);
      await page.screenshot({ path: screenshot, fullPage: false, timeout: 30000 }).catch(error => {
        if (!browser?.isConnected() || error.name === 'TimeoutError') throw temporary(error);
        throw error;
      });
      console.log(`Captured ${name}: ${url} -> ${screenshot}`);
      await context.close();
      if (pageErrors.size) renderingDefects.push(`${name}: ${[...pageErrors].join('; ')}`);
    }
    if (renderingDefects.length) {
      throw Object.assign(new Error(`Page rendering errors: ${renderingDefects.join(' | ')}`), { exitCode: 1 });
    }
  } catch (error) {
    console.error(error);
    exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(error); if (!exitCode) exitCode = 75; }
    }
  }
})();
process.on('beforeExit', () => { process.exitCode = exitCode; });
NODE
