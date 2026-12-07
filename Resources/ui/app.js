'use strict';

const send = (type, data = {}) => {
  const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nd;
  if (h) h.postMessage({ type, ...data });
};
const $ = (s) => document.querySelector(s);

function copyText(text, ttl = 0) {
  if (!text) return;
  send('copy', { text, ttl });
  flash(ttl ? `已复制（${ttl}s 后清空）` : '已复制');
}

let flashTimer = null;
function flash(msg, warn = false) {
  const el = $('#toast');
  el.textContent = msg;
  el.classList.toggle('warn', warn);
  el.classList.add('show');
  clearTimeout(flashTimer);
  flashTimer = setTimeout(() => el.classList.remove('show'), 1400);
}

const tabs = [...document.querySelectorAll('.tab')];
const panes = [...document.querySelectorAll('.pane')];
let current = 'translate';

function selectPane(name) {
  current = name;
  tabs.forEach((t) => t.classList.toggle('active', t.dataset.pane === name));
  panes.forEach((p) => p.classList.toggle('active', p.id === 'pane-' + name));
  focusCurrent();
}

function focusCurrent() {
  const map = {
    translate: '#tr-in',
    json: '#js-in',
    password: null,
    calc: '#calc-in',
    ocr: '#ocr-out',
  };
  const sel = map[current];
  if (sel) setTimeout(() => $(sel) && $(sel).focus(), 30);
}

tabs.forEach((t) => t.addEventListener('click', () => selectPane(t.dataset.pane)));

const trIn = $('#tr-in');
const trOut = $('#tr-out');
const trBase = $('#tr-base');
const trModel = $('#tr-model');
const trKey = $('#tr-key');
const trState = $('#tr-keystate');

const TR_DEFAULTS = { baseURL: 'https://api.deepseek.com/v1', model: 'deepseek-chat' };
let trBuffer = '';
let trBusy = false;

function loadTrSettings() {
  try {
    const saved = JSON.parse(localStorage.getItem('tr.settings') || '{}');
    trBase.value = saved.baseURL || TR_DEFAULTS.baseURL;
    trModel.value = saved.model || TR_DEFAULTS.model;
  } catch {
    trBase.value = TR_DEFAULTS.baseURL;
    trModel.value = TR_DEFAULTS.model;
  }
}

function saveTrSettings() {
  localStorage.setItem('tr.settings', JSON.stringify({
    baseURL: trBase.value.trim() || TR_DEFAULTS.baseURL,
    model: trModel.value.trim() || TR_DEFAULTS.model,
  }));
  if (trKey.value.trim()) {
    send('saveKey', { key: trKey.value.trim() });
    trKey.value = '';
  }
  flash('设置已保存');
}

function setTrBusy(on) {
  trBusy = on;
  trOut.classList.toggle('busy', on);
  const go = $('#tr-go');
  if (go) go.disabled = on;
}

function translate(to) {
  const text = trIn.value.trim();
  if (!text) return flash('先输入原文', true);
  if (trBusy) return;
  trBuffer = '';
  trOut.textContent = '';
  $('#tr-copy').hidden = true;
  setTrBusy(true);
  send('translate', {
    text,
    to,
    baseURL: trBase.value.trim() || TR_DEFAULTS.baseURL,
    model: trModel.value.trim() || TR_DEFAULTS.model,
  });
}

// 有汉字就译成英文，否则译成中文
const hasCJK = (t) => /[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/.test(t);
const detectTo = (t) => (hasCJK(t) ? 'en' : 'zh');

function updateDir() {
  const t = trIn.value.trim();
  $('#tr-dir').textContent = t ? (detectTo(t) === 'en' ? '中 → 英' : '英 → 中') : '';
}

$('#tr-go').addEventListener('click', () => translate(detectTo(trIn.value)));
trIn.addEventListener('input', updateDir);

$('#tr-gear').addEventListener('click', () => {
  const el = $('#tr-settings');
  el.hidden = !el.hidden;
  $('#tr-gear').classList.toggle('on', !el.hidden);
  if (!el.hidden) { send('keyStatus'); trBase.focus(); }
});

$('#tr-save').addEventListener('click', saveTrSettings);

trIn.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
    e.preventDefault();
    translate(detectTo(trIn.value));
  }
});

trOut.addEventListener('click', () => {
  if (trBuffer) copyText(trBuffer);
});

$('#tr-copy').addEventListener('click', (e) => {
  e.stopPropagation();
  copyText(trBuffer);
});

const jsIn = $('#js-in');
const jsOut = $('#js-out');
const jsErr = $('#js-err');
const jsPane = $('#pane-json');

let doc = null;

const span = (cls, text) => {
  const el = document.createElement('span');
  el.className = cls;
  el.textContent = text;
  return el;
};

function leafSpan(v) {
  if (v === null) return span('jz', 'null');
  if (typeof v === 'string') return span('js', JSON.stringify(v));
  if (typeof v === 'number') return span('jn2', String(v));
  if (typeof v === 'boolean') return span('jb', String(v));
  return span('jz', String(v));
}

function setErr(msg) {
  jsErr.textContent = msg || '';
  jsErr.classList.toggle('warn', !!msg);
}

function render() {
  jsOut.innerHTML = '';
  if (doc === null) {
    jsIn.hidden = false;
    jsOut.hidden = true;
    return;
  }
  jsIn.hidden = true;
  jsOut.hidden = false;
  jsOut.append(renderNode(doc, null, (nv) => { doc = nv; }, null));
}

function setDoc(v) {
  doc = v;
  setErr('');
  render();
}

// 行内编辑：回车或失焦提交，Esc 取消。onCommit 返回 false 表示拒绝，输入框留在原地标红。
function inlineEdit(el, initial, onCommit) {
  const input = document.createElement('input');
  input.className = 'jed';
  input.value = initial;
  input.spellcheck = false;
  input.style.width = Math.max(initial.length + 2, 6) + 'ch';
  el.replaceWith(input);
  input.focus();
  input.select();

  let finished = false;
  const commit = (submit) => {
    if (finished) return;
    if (!submit) { finished = true; render(); return; }
    if (onCommit(input.value)) { finished = true; render(); return; }
    input.classList.add('bad');
    input.focus();
  };
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); commit(true); }
    else if (e.key === 'Escape') { e.preventDefault(); commit(false); }
  });
  input.addEventListener('blur', () => commit(true));
}

function editLeaf(el, value, write) {
  // 字符串直接编辑正文，其他类型编辑 JSON 字面量；解析不了就当字符串
  const initial = typeof value === 'string' ? value : JSON.stringify(value);
  inlineEdit(el, initial, (text) => {
    let next;
    try { next = JSON.parse(text); }
    catch { next = text; }
    write(next);
    flash('已修改');
    return true;
  });
}

function editKey(el, key, rename) {
  inlineEdit(el, key, (text) => {
    const next = text.trim();
    if (!next) { flash('键名不能为空', true); return false; }
    if (!rename(next)) { flash('键名重复', true); return false; }
    flash('已重命名');
    return true;
  });
}

function renderNode(v, key, write, rename) {
  const box = document.createElement('div');
  box.className = 'jv';
  const line = document.createElement('div');
  line.className = 'jl';
  const isObj = v !== null && typeof v === 'object';

  const keySpan = () => {
    const el = span('jk', key);
    el.title = '双击改键名';
    el.addEventListener('dblclick', (e) => {
      e.stopPropagation();
      if (rename) editKey(el, key, rename);
    });
    return el;
  };

  if (isObj) {
    const isArr = Array.isArray(v);
    const entries = isArr ? v.map((x, i) => [i, x]) : Object.entries(v);
    const open = isArr ? '[' : '{';
    const close = isArr ? ']' : '}';

    const caret = document.createElement('button');
    caret.className = 'jcaret';
    caret.textContent = '\u25be';
    caret.hidden = entries.length === 0;
    line.append(caret);
    if (key !== null) line.append(keySpan(), span('jp', ': '));
    line.append(span('jp', entries.length === 0 ? open + close : open));
    box.append(line);
    if (entries.length === 0) return box;

    const kids = document.createElement('div');
    kids.className = 'jkids';
    entries.forEach(([k, x]) => {
      const childWrite = (nv) => { v[k] = nv; };
      let childRename = null;
      if (!isArr) {
        childRename = (nk) => {
          if (nk !== k && Object.prototype.hasOwnProperty.call(v, nk)) return false;
          const next = {};
          Object.keys(v).forEach((kk) => { next[kk === k ? nk : kk] = v[kk]; });
          Object.keys(v).forEach((kk) => delete v[kk]);
          Object.assign(v, next);
          return true;
        };
      }
      kids.append(renderNode(x, isArr ? null : k, childWrite, childRename));
    });
    box.append(kids);

    const tail = document.createElement('div');
    tail.className = 'jl jclose';
    tail.append(span('jp', close));
    box.append(tail);

    caret.addEventListener('click', (e) => {
      e.stopPropagation();
      box.classList.toggle('collapsed');
    });
  } else {
    if (key !== null) line.append(keySpan(), span('jp', ': '));
    const leaf = leafSpan(v);
    leaf.title = '双击修改';
    leaf.addEventListener('dblclick', (e) => {
      e.stopPropagation();
      editLeaf(leaf, v, write);
    });
    line.append(leaf);
    box.append(line);
  }
  return box;
}

// 空状态：文本框只作为粘贴入口；有内容后全靠树本身编辑
function commitEntry() {
  const raw = jsIn.value.trim();
  if (!raw) return;
  try {
    setDoc(JSON.parse(raw));
    jsIn.value = '';
  } catch (e) {
    setErr(e.message.replace(/ in JSON at .*$/, ''));
  }
}

jsIn.addEventListener('paste', () => setTimeout(commitEntry, 0));
jsIn.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') { e.preventDefault(); commitEntry(); }
});

// 整段粘贴覆盖整棵树
jsPane.addEventListener('paste', (e) => {
  if (e.target === jsIn || e.target.closest('.jed')) return;
  const text = e.clipboardData ? e.clipboardData.getData('text').trim() : '';
  if (!text) return;
  e.preventDefault();
  try { setDoc(JSON.parse(text)); flash('已替换'); }
  catch { flash('剪贴板不是合法 JSON', true); }
});

const sortKeys = (v) => {
  if (Array.isArray(v)) return v.map(sortKeys);
  if (v && typeof v === 'object') {
    const out = {};
    Object.keys(v).sort().forEach((k) => (out[k] = sortKeys(v[k])));
    return out;
  }
  return v;
};

$('#js-sort').addEventListener('click', () => {
  if (doc === null) return;
  doc = sortKeys(doc);
  render();
  flash('已按键排序');
});

$('#js-copy').addEventListener('click', () => {
  const text = doc === null ? jsIn.value : JSON.stringify(doc, null, 2);
  if (text.trim()) copyText(text);
});

$('#js-clear').addEventListener('click', () => {
  doc = null;
  jsIn.value = '';
  setErr('');
  render();
  jsIn.focus();
});

const SETS = {
  lower: 'abcdefghijklmnopqrstuvwxyz',
  upper: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
  digits: '0123456789',
  symbols: '!@#$%^&*()-_=+[]{};:,.?/',
};
const AMBIGUOUS = /[Il1O0o]/g;

function rnd(n) {
  const limit = Math.floor(4294967296 / n) * n;
  const buf = new Uint32Array(1);
  let v;
  do { window.crypto.getRandomValues(buf); v = buf[0]; } while (v >= limit);
  return v % n;
}

function pwOptions() {
  return {
    length: +$('#pw-len').value,
    lower: $('#pw-lower').checked,
    upper: $('#pw-upper').checked,
    digits: $('#pw-digits').checked,
    symbols: $('#pw-symbols').checked,
    noAmbiguous: $('#pw-noamb').checked,
  };
}

function makePassword(o) {
  const pool = [];
  const must = [];
  ['lower', 'upper', 'digits', 'symbols'].forEach((k) => {
    if (!o[k]) return;
    let set = SETS[k];
    if (o.noAmbiguous) set = set.replace(AMBIGUOUS, '');
    if (!set) return;
    pool.push(set);
    must.push(set[rnd(set.length)]);
  });
  const flat = pool.join('');
  if (!flat) return '';
  const target = Math.max(o.length, must.length);
  const chars = must.slice();
  while (chars.length < target) {
    chars.push(flat[rnd(flat.length)]);
  }
  for (let i = chars.length - 1; i > 0; i--) {
    const j = rnd(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

const pwOut = $('#pw-out');

function regenPassword() {
  const o = pwOptions();
  $('#pw-lenv').textContent = o.length;
  pwOut.textContent = makePassword(o);
}

['#pw-len', '#pw-lower', '#pw-upper', '#pw-digits', '#pw-symbols', '#pw-noamb']
  .forEach((sel) => $(sel).addEventListener('input', regenPassword));

$('#pw-gen').addEventListener('click', regenPassword);
$('#pw-copy').addEventListener('click', () => copyText(pwOut.textContent, 30));
pwOut.addEventListener('click', () => copyText(pwOut.textContent, 30));

const FN = {
  sqrt: Math.sqrt, abs: Math.abs, sin: Math.sin, cos: Math.cos, tan: Math.tan,
  ln: Math.log, log: (x) => Math.log10(x), round: Math.round,
  floor: Math.floor, ceil: Math.ceil,
};

function calc(raw) {
  const s = String(raw).replace(/\s+/g, '').replace(/×/g, '*').replace(/÷/g, '/');
  if (!s) return null;
  let i = 0;
  const eat = (c) => { if (s[i] === c) { i++; return true; } return false; };

  function expr() {
    let v = term();
    for (;;) {
      if (eat('+')) v += term();
      else if (eat('-')) v -= term();
      else break;
    }
    return v;
  }
  function term() {
    let v = unary();
    for (;;) {
      if (eat('*')) v *= unary();
      else if (eat('/')) v /= unary();
      else if (eat('%')) v %= unary();
      else break;
    }
    return v;
  }
  function unary() {
    if (eat('-')) return -unary();
    if (eat('+')) return unary();
    return power();
  }
  function power() {
    const base = atom();
    if (eat('^')) return Math.pow(base, unary());
    return base;
  }
  function atom() {
    if (eat('(')) {
      const v = expr();
      if (!eat(')')) throw new Error('缺少右括号');
      return v;
    }
    const rest = s.slice(i);
    const fn = /^(sqrt|abs|sin|cos|tan|ln|log|round|floor|ceil)/.exec(rest);
    if (fn) {
      i += fn[0].length;
      if (!eat('(')) throw new Error(fn[0] + ' 后面要跟括号');
      const v = expr();
      if (!eat(')')) throw new Error('缺少右括号');
      return FN[fn[0]](v);
    }
    if (rest.startsWith('pi')) { i += 2; return Math.PI; }
    if (rest.startsWith('e') && !/[a-z]/i.test(rest[1] || '')) { i += 1; return Math.E; }
    const num = /^(\d+(\.\d*)?|\.\d+)/.exec(rest);
    if (num) { i += num[0].length; return parseFloat(num[0]); }
    throw new Error('看不懂：' + (rest.slice(0, 8) || '（末尾）'));
  }

  const v = expr();
  if (i !== s.length) throw new Error('多余的字符：' + s.slice(i, i + 8));
  if (!isFinite(v)) throw new Error('结果不是有限数');
  return v;
}

function fmtNumber(n) {
  if (Number.isInteger(n) && Math.abs(n) < 1e15) return String(n);
  const rounded = Math.round(n * 1e10) / 1e10;
  return String(rounded);
}

const calcIn = $('#calc-in');
const calcOut = $('#calc-out');
const calcHist = $('#calc-hist');
const history = [];

function updateCalc() {
  const raw = calcIn.value;
  if (!raw.trim()) {
    calcOut.textContent = '';
    calcOut.className = 'calc-out empty';
    calcOut.textContent = '输入算式，回车复制结果';
    return;
  }
  try {
    const v = calc(raw);
    calcOut.className = 'calc-out';
    calcOut.textContent = fmtNumber(v);
  } catch (e) {
    calcOut.className = 'calc-out error';
    calcOut.textContent = e.message;
  }
}

calcOut.addEventListener('click', () => {
  if (calcOut.classList.contains('empty') || calcOut.classList.contains('error')) return;
  copyText(calcOut.textContent);
});

function commitCalc() {
  try {
    const v = calc(calcIn.value);
    if (v === null) return;
    const shown = fmtNumber(v);
    copyText(shown);
    history.unshift({ expr: calcIn.value.trim(), val: shown });
    if (history.length > 30) history.pop();
    renderHistory();
  } catch { /* 出错时回车不做事 */ }
}

function renderHistory() {
  calcHist.innerHTML = '';
  history.forEach((h) => {
    const row = document.createElement('div');
    row.className = 'row';
    const a = document.createElement('span');
    a.className = 'expr';
    a.textContent = h.expr;
    const b = document.createElement('span');
    b.className = 'val';
    b.textContent = h.val;
    a.title = '点击把这条算式填回输入框';
    b.title = '点击复制结果';
    b.addEventListener('click', (e) => {
      e.stopPropagation();
      copyText(h.val);
    });
    row.append(a, b);
    row.addEventListener('click', () => {
      calcIn.value = h.expr;
      updateCalc();
      calcIn.focus();
    });
    calcHist.append(row);
  });
}

calcIn.addEventListener('input', updateCalc);
calcIn.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') { e.preventDefault(); commitCalc(); }
});

const ocrOut = $('#ocr-out');
const ocrPane = $('#pane-ocr');
const ocrImg = $('#ocr-img');

let ocrT0 = 0;

function ocrFromFile(file) {
  if (!file || !file.type.startsWith('image/')) return flash('这不是图片', true);
  const reader = new FileReader();
  reader.onload = () => {
    const url = String(reader.result || '');
    const b64 = url.slice(url.indexOf(',') + 1);
    if (!b64) return;
    ocrImg.src = url;
    ocrImg.hidden = false;
    $('#ocr-ph').hidden = true;
    $('#ocr-hint').textContent = '识别中…';
    ocrT0 = performance.now();
    send('ocr', { image: b64 });
  };
  reader.readAsDataURL(file);
}

// 面板任何位置粘图片都送去识别；粘文字仍然交给原生输入
document.addEventListener('paste', (e) => {
  const items = e.clipboardData ? [...e.clipboardData.items] : [];
  const item = items.find((i) => i.type.startsWith('image/'));
  if (!item) return;
  e.preventDefault();
  if (current !== 'ocr') selectPane('ocr');
  ocrFromFile(item.getAsFile());
});

ocrPane.addEventListener('dragover', (e) => {
  e.preventDefault();
  ocrPane.classList.add('drop');
});
ocrPane.addEventListener('dragleave', () => ocrPane.classList.remove('drop'));
ocrPane.addEventListener('drop', (e) => {
  e.preventDefault();
  ocrPane.classList.remove('drop');
  const files = e.dataTransfer ? e.dataTransfer.files : null;
  if (files && files[0]) ocrFromFile(files[0]);
});

$('#ocr-copy').addEventListener('click', () => {
  if (ocrOut.value.trim()) copyText(ocrOut.value);
});
ocrOut.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
    e.preventDefault();
    if (ocrOut.value.trim()) copyText(ocrOut.value);
  }
});

window.nd = {
  emit(ev) {
    if (ev.e === 'delta') {
      trBuffer += ev.t;
      trOut.textContent = trBuffer;
      trOut.scrollTop = trOut.scrollHeight;
      $('#tr-copy').hidden = false;
    } else if (ev.e === 'done') {
      setTrBusy(false);
      if (trBuffer) flash('完成');
    } else if (ev.e === 'error') {
      setTrBusy(false);
      trOut.textContent = '';
      trOut.innerHTML = '';
      $('#tr-copy').hidden = true;
      const span = document.createElement('span');
      span.className = 'ghost';
      span.textContent = ev.m || '请求失败';
      span.style.color = 'var(--warn)';
      trOut.append(span);
    } else if (ev.e === 'ocr') {
      const text = ev.t || '';
      ocrOut.value = text;
      const secs = ocrT0 ? ` · ${((performance.now() - ocrT0) / 1000).toFixed(2)}s` : '';
      $('#ocr-hint').textContent = (text ? `识别到 ${text.length} 字` : '没识别到文字') + secs;
      if (text) copyText(text);
    } else if (ev.e === 'key') {
      trState.textContent = ev.saved ? 'key 已设置' : 'key 未设置';
      trState.classList.toggle('warn', !ev.saved);
    }
  },
  onExpand(open) {
    if (open) focusCurrent();
  },
};

loadTrSettings();
updateCalc();
regenPassword();
renderHistory();
setTimeout(focusCurrent, 120);
