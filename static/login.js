// 动态码登录沿用服务端会话，登录后带 hash 回到原来的页面。
const form = document.querySelector('#login-form');
const code = document.querySelector('#code');
const field = document.querySelector('.login-code-field');
const error = document.querySelector('#login-error');
const button = form.querySelector('button.primary');
const spinner = button.querySelector('.spinner');
const btnText = button.querySelector('.btn-text');

// Keep one native field for the keyboard, autofill, paste and assistive technology.
const slots = field.querySelector('.code-slots');
const digits = Array.from(slots.children);
slots.hidden = false;

function renderDigits() {
  const start = code.selectionStart ?? code.value.length;
  const end = code.selectionEnd ?? start;
  digits.forEach((slot, i) => {
    slot.textContent = code.value[i] || '';
    slot.classList.toggle('current', i === Math.min(start, digits.length - 1));
    slot.classList.toggle('selected', i >= start && i < end);
  });
}

code.addEventListener('click', event => {
  if (!event.detail || code.selectionStart !== code.selectionEnd) return;
  const index = digits.findIndex(slot => event.clientX < slot.getBoundingClientRect().right);
  const position = Math.min(index < 0 ? digits.length : index, code.value.length);
  code.setSelectionRange(position, Math.min(position + 1, code.value.length));
  renderDigits();
});
document.addEventListener('selectionchange', renderDigits);
code.addEventListener('selectionchange', renderDigits);
code.addEventListener('focus', renderDigits);
window.addEventListener('pageshow', renderDigits);
renderDigits();

code.addEventListener('paste', event => {
  const pasted = event.clipboardData?.getData('text');
  if (!pasted) return;
  const value = pasted.normalize('NFKC').replace(/[\s-]/g, '');
  if (!/^[0-9]{6}$/.test(value)) return;
  event.preventDefault();
  code.value = value;
  code.setSelectionRange(value.length, value.length);
  code.dispatchEvent(new Event('input', { bubbles: true }));
});

code.addEventListener('input', () => {
  const normalized = code.value.normalize('NFKC').replace(/[^0-9]/g, '');
  if (normalized !== code.value) {
    const caret = code.value.slice(0, code.selectionStart).normalize('NFKC').replace(/[^0-9]/g, '').length;
    code.value = normalized;
    code.setSelectionRange(caret, caret);
  }
  renderDigits();
  error.textContent = '';
  code.removeAttribute('aria-invalid');
  field.classList.remove('shake');
});

form.addEventListener('submit', async event => {
  event.preventDefault();
  if (button.disabled) return;
  button.disabled = true;
  button.classList.add('loading');
  button.setAttribute('aria-busy', 'true');
  spinner.hidden = false;
  btnText.hidden = true;
  error.textContent = '';
  try {
    const response = await fetch(form.action, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: code.value }),
    });
    if (response.ok) {
      const consent = /^#oauth-request=([A-Za-z0-9_-]{43})$/.exec(location.hash);
      location.replace(consent ? '/oauth/consent#request=' + consent[1] : '/' + location.hash);
      return;
    }
    const detail = await response.json().catch(() => null);
    error.textContent = detail?.error || '暂时无法登录，请重试';
    if (response.status === 400) code.setAttribute('aria-invalid', 'true');
    field.classList.remove('shake');
    void field.offsetWidth;
    field.classList.add('shake');
  } catch {
    error.textContent = '暂时无法连接，请重试';
  } finally {
    button.disabled = false;
    button.classList.remove('loading');
    button.removeAttribute('aria-busy');
    spinner.hidden = true;
    btnText.hidden = false;
  }
});
