function normalize(value) {
  try {
    const u = new URL(value);
    if (u.protocol !== 'https:' || !['www.swisstransfer.com', 'swisstransfer.com'].includes(u.hostname) || u.username || u.password || (u.port && u.port !== '443')) return null;
    const m = u.pathname.match(/^\/dl?\/([a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12})\/?$/i);
    return m ? `https://www.swisstransfer.com/${u.pathname.split('/')[1]}/${m[1].toLowerCase()}` : null;
  } catch { return null; }
}

const recent = new Map();
async function launch(url, force = false) {
  const link = normalize(url);
  if (!link) return {ok: false, error: 'Non è un link SwissTransfer di download.'};
  if (!force && Date.now() - (recent.get(link) || 0) < 15000) return {ok: true};
  try {
    const result = await chrome.runtime.sendNativeMessage('it.giulioschiavo.swisstransfer', {url: link});
    if (result.ok) recent.set(link, Date.now());
    return result;
  } catch {
    return {ok: false, error: 'Collegamento alla app non disponibile. Verifica che SwissTransfer sia installata in Applicazioni.'};
  }
}

chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (message.type !== 'auto-download' || sender.frameId !== 0 || !normalize(sender.url)) return;
  // Use the actual tab/frame URL supplied by Chrome, not arbitrary page input.
  launch(sender.url).then(respond);
  return true;
});

chrome.action.onClicked.addListener(async tab => {
  const result = await launch(tab.url, true);
  await chrome.action.setBadgeText({tabId: tab.id, text: result.ok ? '✓' : '!'});
  await chrome.action.setTitle({tabId: tab.id, title: result.ok ? 'Download aperto nella Suisser' : result.error});
});
