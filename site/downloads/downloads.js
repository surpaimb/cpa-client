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
  choice.querySelector('.detected').hidden = false;
}

const guide = document.getElementById('guide');
const link = document.getElementById('guide-link');
if (typeof guide.showModal === 'function') {
  link.setAttribute('aria-haspopup', 'dialog');
  link.addEventListener('click', (event) => {
    event.preventDefault();
    guide.showModal();
  });
  guide.addEventListener('click', (event) => {
    if (event.target !== guide) return;
    const rect = guide.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) guide.close();
  });
}
