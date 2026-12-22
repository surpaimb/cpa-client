(() => {
  'use strict';
  const el = (id) => document.getElementById(id),
    popup = el('apply'),
    intro = el('intro'),
    mail = el('email'),
    form = el('request');
  const demo =
    '云帆 API 希望接入 Codex 和 Claude Code，并一起编写教程。\n官网 https://example.com\n联系邮箱 team@example.com';
  const options = Array.from(form.querySelectorAll('input[type=checkbox]'));
  const addresses = () =>
    Array.from(
      new Set(
        intro.value.match(
          /[a-z0-9.!#$%&'*+\/=?^_\x60{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,63}(?![a-z0-9-])/gi,
        ) || [],
      ),
    );
  const validEmail = (v) => /^[^\s@]+@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,63}$/i.test(v);
  let manual = false,
    pending = false;
  function flag(input, msg = '') {
    const error = el(input.id + '-error');
    error.hidden = !msg;
    error.textContent = msg;
    input.parentElement.classList.toggle('negative', !!msg);
    input.setAttribute('aria-invalid', String(!!msg));
  }
  function readIntro() {
    el('count').textContent = intro.value.length;
    const found = addresses();
    if (!manual) {
      mail.value = found.length === 1 ? found[0] : '';
      el('recognized').hidden = !mail.value;
      flag(mail, found.length > 1 ? '识别出多个邮箱，请在这里填写一个回信地址。' : '');
    }
    flag(intro);
    el('example').hidden = (!!intro.value && intro.value !== demo) || (manual && !!mail.value);
    el('example').querySelector('span').textContent = intro.value === demo ? '清空示例' : '填入示例';
  }
  function sample() {
    const remove = intro.value === demo;
    manual = false;
    intro.value = remove ? '' : demo;
    options.forEach((o, i) => (o.checked = !remove && i < 2));
    readIntro();
  }
  el('example').onclick = sample;
  intro.addEventListener('input', readIntro);
  mail.addEventListener('input', () => {
    manual = true;
    el('recognized').hidden = true;
    el('example').hidden = !!mail.value || !!intro.value;
    flag(mail);
  });
  function validate() {
    const text = intro.value.trim(),
      address = mail.value.trim();
    const sensitive =
      /(?:\b(?:(?:sk|cr)[-_][a-z0-9_-]{10,}|cpa_[a-z0-9_-]{20,}|cpa-[a-z0-9]{24,})|bearer\s+\S{8,}|(?:密钥|密码|api[_ -]?key|access[_ -]?token)\s*[=:：]\s*\S{5,})/i;
    flag(intro);
    flag(mail);
    if (sensitive.test(text)) {
      flag(intro, '请先移除密钥、密码等敏感内容。');
    } else if (
      !addresses()
        .reduce((s, addr) => s.split(addr).join(''), text)
        .trim() ||
      text.length < 2
    ) {
      flag(intro, '请简单介绍你的项目和合作想法。');
    }
    if (!address)
      flag(
        mail,
        addresses().length > 1
          ? '介绍中有多个邮箱，请指定一个回信地址。'
          : '请补充联系邮箱，以便我们回复。',
      );
    else if (!validEmail(address) || mail.validity.typeMismatch || address.includes('..'))
      flag(mail, '请检查邮箱格式，例如 team@example.com。');
    if (
      text.includes('云帆 API 希望接入 Codex 和 Claude Code') ||
      /@(?:[^@.]+\.)*example\.(?:com|net|org)$/i.test(address)
    ) {
      flag(intro, '请将示例换成你的项目介绍和联系邮箱。');
    }
    const bad = form.querySelector('[aria-invalid=true]');
    if (bad) {
      bad.focus();
      return false;
    }
    return true;
  }
  const submit = el('submit'),
    failure = el('failure');
  const actions = [submit, el('example'), ...options, mail, intro];
  function busy(active) {
    pending = active;
    actions.forEach((button) => (button.disabled = active));
    form.setAttribute('aria-busy', String(active));
    submit.querySelector('span').textContent = active ? '提交中…' : '提交申请';
  }
  function showDone(address, number) {
    el('confirmed').textContent = address;
    el('number').textContent = number;
    el('entry').hidden = true;
    el('done').hidden = false;
    popup.setAttribute('aria-labelledby', 'successTitle');
    el('successTitle').focus({ preventScroll: true });
    popup.scrollTop = 0;
  }
  const messages = {
    invalid: '请检查项目介绍和联系邮箱。',
    private: '请移除密钥、密码等敏感内容后再提交。',
    limit: '提交次数较多，请稍后再试。',
  };
  form.addEventListener('input', () => {
    failure.hidden = true;
  });
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    failure.hidden = true;
    if (pending || !el('done').hidden || !validate()) return;
    const email = mail.value.trim();
    const data = {
      intro: intro.value.trim(),
      email,
      goals: options.filter((o) => o.checked).map((o) => o.value),
    };
    busy(true);
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), 14000);
    let message = '暂时无法确认提交结果，请保留内容，稍后用相同信息重试。';
    try {
      const response = await fetch('/partners/apply', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(data),
        mode: 'same-origin',
        referrerPolicy: 'same-origin',
        credentials: 'omit',
        cache: 'no-store',
        signal: abort.signal,
        redirect: 'error',
      });
      const result = await response.json();
      if (response.ok && /^CPA-[A-F0-9]{16}$/.test(result.number)) {
        showDone(email, result.number);
        return;
      }
      if (Object.hasOwn(messages, result.error)) message = messages[result.error];
    } catch {
      /* An identical retry returns the saved receipt. */
    } finally {
      clearTimeout(timer);
      busy(false);
    }
    failure.textContent = message;
    failure.hidden = false;
    failure.focus();
  });
  el('close').onclick = el('back').onclick = () => popup.close();
  popup.addEventListener('close', () => {
    // A user may dismiss the dialog while waiting. Reopening shows the result.
    if (!el('done').hidden) {
      form.reset();
      manual = false;
      readIntro();
      el('done').hidden = true;
      el('entry').hidden = false;
      popup.setAttribute('aria-labelledby', 'dialogTitle');
    }
  });
  busy(false);
})();
