// Screenshots each scene of a rendered mock-up page: node tools/shots.js page.html outdir  (needs Playwright)
const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ deviceScaleFactor: 1, viewport: { width: 1600, height: 1200 } });
  await p.goto('file://' + process.argv[2]);
  const scenes = await p.$$('.scene > svg');
  for (let i = 0; i < scenes.length; i++) await scenes[i].screenshot({ path: process.argv[3] + '/g' + (i + 1) + '.png', omitBackground: true });
  await b.close();
})();
