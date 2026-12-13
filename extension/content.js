// Runs only on SwissTransfer /d/ and /dl/ pages; no browsing-history access.
chrome.runtime.sendMessage({type: 'auto-download'}, result => {
  if (chrome.runtime.lastError || !result || result.ok) return;
  function notice() {
    const banner = document.createElement('div');
    banner.textContent = result.error;
    banner.style.cssText = 'position:fixed;z-index:2147483647;right:16px;top:16px;max-width:380px;padding:16px;background:#fff;color:#222;border:1px solid #ccc;border-radius:10px;box-shadow:0 4px 20px #0002;font:14px system-ui;';
    banner.addEventListener('click', () => banner.remove());
    document.body.appendChild(banner);
  }
  if (document.body) notice(); else document.addEventListener('DOMContentLoaded', notice, {once: true});
});
