// 动态码登录沿用服务端会话，登录后带 hash 回到原来的页面。
const page = document.querySelector('.login-page--code');
const form = document.querySelector('#login-form');
const code = document.querySelector('#code');
const field = document.querySelector('.login-code-field');
const status = document.querySelector('#login-status');
const error = document.querySelector('#login-error');
const button = document.querySelector('#login-submit');
const buttonText = button.querySelector('.btn-text');

// 六格只负责显示，键盘、粘贴和系统填码共用原生输入框。
const slots = field.querySelector('.code-slots');
const digits = Array.from(slots.children);
slots.hidden = false;
const complete = /^[0-9]{6}$/;
const normalize = value => value.normalize('NFKC').replace(/[^0-9]/g, '');
let lastValue = '';
let checking = false;
let retryAllowed = false;

const viewport = window.visualViewport;
const touch = matchMedia('(pointer:coarse)');
let keyboardTimer;

function resetKeyboard() {
  clearTimeout(keyboardTimer);
  delete page.dataset.keyboard;
}

function fitCard() {
  if (!viewport || viewport.scale !== 1) return;
  page.style.setProperty('--login-visible-height', viewport.height + 'px');
  if (!touch.matches || document.activeElement !== code) return;
  if (window.innerHeight - viewport.height > 48) {
    clearTimeout(keyboardTimer);
    page.dataset.keyboard = 'open';
  } else if (page.dataset.keyboard === 'open') {
    resetKeyboard();
  }
}

function prepareKeyboard() {
  if (!touch.matches || page.dataset.keyboard) return;
  page.dataset.keyboard = 'opening';
  fitCard();
  // 硬件键盘或浏览器拦住软键盘时，可视高度不会缩小。
  if (page.dataset.keyboard === 'opening') keyboardTimer = setTimeout(resetKeyboard, 700);
}

viewport?.addEventListener('resize', fitCard);
code.addEventListener('blur', resetKeyboard);
// WebKit 可把空白处的拖动交给系统视口。输入框仍可用原生长按菜单。
page.addEventListener('touchmove', event => {
  if (event.target !== code && event.cancelable) event.preventDefault();
}, {passive: false});

function renderText(target, text) {
  if (target.textContent === text) return;
  target.replaceChildren();
  if (!text) return;
  const label = document.createElement('span');
  label.textContent = text;
  target.append(label);
}

function renderDigits() {
  const start = code.selectionStart ?? code.value.length;
  const end = code.selectionEnd ?? start;
  digits.forEach((slot, i) => {
    renderText(slot, code.value[i] || '');
    slot.classList.toggle('current', i === Math.min(start, digits.length - 1));
    slot.classList.toggle('selected', i >= start && i < end);
  });
}

function feedback(message = '输满 6 位自动登录', problem = '', canRetry = false) {
  renderText(status, message);
  renderText(error, problem);
  retryAllowed = canRetry;
  button.disabled = checking;
  renderText(buttonText, checking ? '验证中…' : canRetry ? '重试' : '登录');
}

function syncInput(event) {
  if (event?.isComposing) return;
  const value = normalize(code.value);
  if (value !== code.value) {
    const caret = normalize(code.value.slice(0, code.selectionStart)).length;
    code.value = value;
    code.setSelectionRange(caret, caret);
  }
  renderDigits();
  if (value === lastValue) return;
  lastValue = value;
  code.removeAttribute('aria-invalid');
  if (checking) return;
  if (complete.test(value)) void verifyCode();
  else feedback();
}

code.addEventListener('click', event => {
  prepareKeyboard();
  if (!event.detail || code.selectionStart !== code.selectionEnd) return;
  const index = digits.findIndex(slot => event.clientX < slot.getBoundingClientRect().right);
  const position = Math.min(index < 0 ? digits.length : index, code.value.length);
  code.setSelectionRange(position, Math.min(position + 1, code.value.length));
  renderDigits();
});
document.addEventListener('selectionchange', renderDigits);
code.addEventListener('selectionchange', renderDigits);
code.addEventListener('focus', () => {
  prepareKeyboard();
  renderDigits();
});
for (const event of ['input', 'change', 'compositionend']) code.addEventListener(event, syncInput);
window.addEventListener('pageshow', syncInput);

code.addEventListener('paste', event => {
  if (!event.clipboardData) return;
  event.preventDefault();
  const value = event.clipboardData.getData('text/plain').normalize('NFKC').replace(/[\s-]/g, '');
  if (!/^[0-9]{1,6}$/.test(value)) return;
  if (complete.test(value)) {
    code.setRangeText(value, 0, code.value.length, 'end');
  } else {
    const {selectionStart: start, selectionEnd: end} = code;
    if (code.value.length - (end - start) + value.length > code.maxLength) return;
    code.setRangeText(value, start, end, 'end');
  }
  syncInput();
});

async function verifyCode() {
  const submitted = code.value;
  if (checking || !complete.test(submitted)) return;
  checking = true;
  field.setAttribute('aria-busy', 'true');
  feedback('正在验证…');
  let problem;
  let invalid = false;
  let canRetry = true;
  try {
    const response = await fetch(form.action, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: submitted }),
    });
    if (response.ok) {
      const consent = /^#oauth-(request|device|edit)=([A-Za-z0-9_-]{43})$/.exec(location.hash);
      location.replace(consent ? '/oauth/consent#' + consent[1] + '=' + consent[2] : '/' + location.hash);
      return;
    }
    const detail = await response.json().catch(() => null);
    problem = detail?.error || '暂时无法登录';
    invalid = response.status === 400;
    canRetry = response.status >= 500;
  } catch {
    problem = '暂时无法连接';
  }
  checking = false;
  field.removeAttribute('aria-busy');
  if (invalid && code.value !== submitted) {
    // 用户已改码，旧验证码的拒绝结果不标到新输入上。
    if (complete.test(code.value)) void verifyCode();
    else feedback();
    return;
  }
  if (invalid) {
    code.setAttribute('aria-invalid', 'true');
    if (document.activeElement === code) code.select();
    renderDigits();
  }
  feedback('', problem, canRetry && complete.test(code.value));
}

form.addEventListener('submit', event => {
  event.preventDefault();
  if (retryAllowed) void verifyCode();
  else syncInput();
});
syncInput();
if (matchMedia('(hover:hover) and (pointer:fine)').matches) code.focus({preventScroll: true});
