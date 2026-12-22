'use strict';

function detectDesktop({ userAgentData, userAgent = '', platform = '', maxTouchPoints = 0 }) {
  const hint = userAgentData?.platform;
  if (userAgentData?.mobile || /Android|iPhone|iPad|iPod|Mobile|Windows Phone|CrOS/i.test(userAgent)) return;
  // iPadOS can use a desktop Safari user agent and MacIntel platform.
  if (maxTouchPoints > 1 && /Mac/i.test([hint, platform, userAgent].join(' '))) return;
  if (hint) {
    if (/^Windows$/i.test(hint)) return 'win';
    if (/^macOS$/i.test(hint)) return 'mac';
    return;
  }
  if (/Windows NT|Win64|Win32/i.test(userAgent)) return 'win';
  if (/Macintosh|Mac OS X/i.test(userAgent)) return 'mac';
  if (/Linux/i.test(userAgent)) return;
  if (/^Win/i.test(platform)) return 'win';
  if (/^Mac/i.test(platform)) return 'mac';
}

const os = detectDesktop(navigator);
if (os) {
  const choice = document.getElementById(os);
  choice.classList.add('current');
  const download = choice.querySelector('a');
  download.title += ' · 当前系统';
  download.setAttribute('aria-label', (download.getAttribute('aria-label') || download.textContent) + '，当前系统');
}

// Only the partnership page lacks release substitution. Use the public version,
// never a URL from the feed. If unavailable, the links lead to the download page.
async function linkCurrentRelease(label) {
  try {
    const response = await fetch('/downloads/update.json', { credentials: 'omit', cache: 'no-store' });
    if (!response.ok) return;
    const { version } = await response.json();
    if (typeof version !== 'string' || !/^\d{1,9}\.\d{1,9}\.\d{1,9}$/.test(version)) return;
    for (const [id, suffix] of [['mac', 'macos-universal.dmg'], ['win', 'windows-x64-setup.exe']]) {
      const link = document.querySelector('#' + id + ' a');
      link.href = '/downloads/CPA-' + version + '-' + suffix;
      link.download = '';
    }
    label.textContent = 'v' + version;
    label.href = 'https://github.com/surpaimb/cpa-client/releases/tag/v' + version;
  } catch { /* Keep the static fallback. */ }
}
const release = document.getElementById('version');
if (release) linkCurrentRelease(release);

for (const control of document.querySelectorAll('[data-dialog]')) {
  const dialog = document.getElementById(control.dataset.dialog);
  if (!dialog?.showModal) continue;
  control.setAttribute('aria-haspopup', 'dialog');
  control.addEventListener('click', (event) => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    dialog.showModal();
  });
}
for (const dialog of document.querySelectorAll('dialog')) {
  dialog.addEventListener('click', (event) => {
    if (event.target !== dialog) return;
    const rect = dialog.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) dialog.close();
  });
}
const applyDialog = document.getElementById('apply');
if (applyDialog?.showModal && location.hash === '#apply') {
  applyDialog.showModal();
  applyDialog.addEventListener('close', () => history.replaceState(null, '', location.pathname), { once: true });
}

// Links and all provider descriptions are available without JavaScript.
const list = document.querySelector('#providers .providers');
if (list) {
  const tabs = [...list.querySelectorAll('a')];
  list.setAttribute('role', 'tablist');
  list.setAttribute('aria-labelledby', 'provider-title');
  function select(tab) {
    for (const item of tabs) {
      const chosen = item === tab;
      item.setAttribute('aria-selected', String(chosen));
      item.tabIndex = chosen ? 0 : -1;
      document.getElementById(item.hash.slice(1)).hidden = !chosen;
    }
  }
  for (const [index, tab] of tabs.entries()) {
    const panel = document.getElementById(tab.hash.slice(1));
    tab.setAttribute('role', 'tab');
    tab.setAttribute('aria-controls', panel.id);
    panel.setAttribute('role', 'tabpanel');
    panel.setAttribute('aria-labelledby', tab.id);
    tab.addEventListener('click', (event) => {
      event.preventDefault();
      select(tab);
      history.replaceState(null, '', location.pathname + location.search + tab.hash);
    });
    tab.addEventListener('keydown', (event) => {
      const next = {ArrowLeft: index - 1, ArrowRight: index + 1, Home: 0, End: tabs.length - 1, ' ': index}[event.key];
      if (typeof next !== 'number') return;
      event.preventDefault();
      const dest = tabs[(next + tabs.length) % tabs.length];
      dest.focus();
      dest.click();
    });
  }
  const syncSelection = () => select(tabs.find(item => item.hash === location.hash) || document.getElementById('select-infistar'));
  syncSelection();
  window.addEventListener('hashchange', syncSelection);
}
