import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright-core';

const BRAVE_PATH = '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser';
const APP_URL = process.env.APP_URL || 'http://127.0.0.1:5173';
const OUT_DIR = path.resolve(process.cwd(), '../docs/verification-screenshots');
fs.mkdirSync(OUT_DIR, { recursive: true });

async function main() {
  const browser = await chromium.launch({
    executablePath: BRAVE_PATH,
    headless: true,
    args: [
      '--headless=new',
      '--no-sandbox',
      '--use-gl=angle',
      '--use-angle=swiftshader',
      '--enable-unsafe-swiftshader',
      '--ignore-gpu-blocklist',
    ],
  });

  const consoleErrors = [];
  const pageErrors = [];

  try {
    const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
    const page = await context.newPage();

    page.on('console', (msg) => {
      if (msg.type() === 'error') consoleErrors.push(msg.text());
    });
    page.on('pageerror', (err) => pageErrors.push(String(err)));

    console.log('1. Opening onboarding view...');
    await page.goto(APP_URL, { waitUntil: 'networkidle' });
    await page.waitForSelector('h1:has-text("SUMER: River of Decrees")', { timeout: 15000 });
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(OUT_DIR, '01-onboarding-desktop.png'), fullPage: false });

    const uid = `ensi_${Date.now().toString().slice(-6)}`;
    console.log(`2. Registering ruler ${uid}...`);
    await page.fill('input[placeholder="gilgamesh"]', uid);
    await page.fill('input[type="password"]', 'bronze1234');
    await page.fill('input[placeholder="New Uruk"]', 'New Uruk');
    await page.fill('input[placeholder="Ensi Gilgamesh"]', 'Lugal Gilgamesh');
    await page.click('button:has-text("Claim Your Silt Island")');

    await page.waitForSelector('.resource-bar', { timeout: 15000 });
    await page.waitForTimeout(1200); // allow PixiJS diorama to render frames
    await page.screenshot({ path: path.join(OUT_DIR, '02-city-diorama-desktop.png') });

    // Upgrade Ziggurat & dispatch Dilmun barge
    await page.click('button:has-text("Upgrade Great Ziggurat")');
    await page.waitForTimeout(400);
    await page.click('button:has-text("Dilmun (Copper)")');
    await page.waitForTimeout(400);

    // Open Command Palette via button
    console.log('3. Testing / Command Palette...');
    await page.click('button.btn-palette');
    await page.waitForSelector('.palette-modal input', { timeout: 5000 });
    await page.waitForTimeout(250);
    await page.screenshot({ path: path.join(OUT_DIR, '03-command-palette.png') });
    await page.keyboard.press('Escape');

    // Switch to Two-Rivers Map
    console.log('4. Inspecting Two-Rivers Strategic Basin Map...');
    await page.click('nav button:has-text("Two-Rivers Map")');
    await page.waitForTimeout(1200);
    // Click near center of map canvas to select a hex
    const mapBox = await page.locator('.canvas-stage').boundingBox();
    if (mapBox) {
      await page.mouse.click(mapBox.x + mapBox.width * 0.5, mapBox.y + mapBox.height * 0.5);
      await page.waitForTimeout(400);
    }
    await page.screenshot({ path: path.join(OUT_DIR, '04-world-map-desktop.png') });

    // Warfare & Stele Simulator
    console.log('5. Running Battle Simulation & Stele Chronicle...');
    await page.click('nav button:has-text("Warfare & Stele")');
    await page.waitForSelector('button:has-text("Simulate 4-Phase Odds")', { timeout: 10000 });
    await page.click('button:has-text("Simulate 4-Phase Odds")');
    await page.waitForSelector('.stele-frame', { timeout: 10000 });
    await page.click('button:has-text("Phase 3:")');
    await page.waitForTimeout(300);
    await page.screenshot({ path: path.join(OUT_DIR, '05-warfare-stele-desktop.png') });

    // Diplomacy & Edubba Tech Tree
    console.log('6. Inspecting Edubba Tech Tree & Clay Contracts...');
    await page.click('nav button:has-text("Edubba & Contracts")');
    await page.waitForSelector('button:has-text("Stamp Clay Contract")', { timeout: 10000 });
    await page.click('button:has-text("Stamp Clay Contract")');
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(OUT_DIR, '06-diplomacy-tech-desktop.png') });

    // Throne Room, Court Petition, MCP Seal Minting & Live MCP E2E Calls!
    console.log('7. Testing Throne Room, MCP Seal & 7-Day Cutoff live...');
    await page.click('nav button:has-text("Throne & MCP")');
    await page.waitForSelector('button:has-text("Mint Cylinder Seal")', { timeout: 10000 });

    // Resolve first Court Petition if open
    const petBtn = page.locator('.petition-choice-btn').first();
    if (await petBtn.count()) {
      await petBtn.click();
      await page.waitForTimeout(400);
    }

    // Mint a default Royal Scribe MCP Seal
    await page.click('button:has-text("Mint Cylinder Seal")');
    await page.waitForSelector('.token-reveal pre', { timeout: 10000 });
    const snippet = await page.locator('.token-reveal pre').textContent();
    const tokenMatch = snippet?.match(/Bearer (sumer_seal_[a-f0-9]+)/);
    if (!tokenMatch) throw new Error('Failed to parse minted MCP seal token');
    const rawSeal = tokenMatch[1];

    // Call live MCP endpoint with the newly minted Royal Scribe token!
    const callMCP = async (method, params) => {
      const resp = await fetch(`${APP_URL}/v1/mcp`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${rawSeal}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
      });
      return { status: resp.status, json: await resp.json() };
    };

    const r1 = await callMCP('resources/read', { uri: 'sumer://empire/overview' });
    if (r1.status !== 200) throw new Error(`MCP read failed: ${r1.status}`);
    const r2 = await callMCP('tools/call', {
      name: 'maintain_canals_and_fallow',
      arguments: { farming_mode: 'balanced' },
    });
    if (r2.status !== 200) throw new Error(`MCP upkeep failed: ${r2.status}`);
    const r3 = await callMCP('tools/call', {
      name: 'dispatch_army',
      arguments: { target_city_id: 'city-npc-1', units: { levy: 5 } },
    });
    if (r3.status !== 403) throw new Error(`Expected Royal Scribe 403 scope block, got ${r3.status}`);

    // Trigger 7-day expiry button in browser and prove MCP returns 403 THRONE_SILENT_LEASE_EXPIRED
    await page.click('button:has-text("Test 7-Day Cutoff")');
    await page.waitForTimeout(400);
    const r4 = await callMCP('resources/read', { uri: 'sumer://throne/lease' });
    if (r4.status !== 403 || r4.json?.error?.message !== 'THRONE_SILENT_LEASE_EXPIRED') {
      throw new Error(`Expected 403 THRONE_SILENT_LEASE_EXPIRED, got ${r4.status} ${JSON.stringify(r4.json)}`);
    }

    // Reclaim the Throne in browser -> MCP restored!
    await page.click('button:has-text("Stamp Clay Seal (Sit on Throne)")');
    await page.waitForTimeout(500);
    const r5 = await callMCP('resources/read', { uri: 'sumer://throne/lease' });
    if (r5.status !== 200) throw new Error(`Expected MCP restored after Throne checkin, got ${r5.status}`);

    await page.waitForTimeout(600);
    await page.screenshot({ path: path.join(OUT_DIR, '07-throne-mcp-desktop.png'), fullPage: true });

    // Mobile 390x844 visual & overflow audit
    console.log('8. Checking Mobile 390x844 layout...');
    await page.setViewportSize({ width: 390, height: 844 });
    await page.click('nav button:has-text("City Diorama")');
    await page.waitForTimeout(900);
    const mobileOverflow = await page.evaluate(() => document.documentElement.scrollWidth > window.innerWidth + 2);
    await page.screenshot({ path: path.join(OUT_DIR, '08-city-mobile.png'), fullPage: false });

    await page.click('nav button:has-text("Throne & MCP")');
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(OUT_DIR, '09-throne-mobile.png'), fullPage: false });

    console.log('Verification Summary:', {
      screenshotsSaved: 9,
      mobileHorizontalOverflow: mobileOverflow,
      consoleErrorsCount: consoleErrors.length,
      pageErrorsCount: pageErrors.length,
    });
    if (consoleErrors.length > 0) console.error('Console errors:', consoleErrors);
    if (pageErrors.length > 0) console.error('Page errors:', pageErrors);
    if (consoleErrors.length > 0 || pageErrors.length > 0) {
      process.exitCode = 1;
    }
  } finally {
    await browser.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
