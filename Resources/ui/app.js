'use strict';

const send = (type, data = {}) => {
  const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nd;
  if (h) h.postMessage({ type, ...data });
};
const $ = (s) => document.querySelector(s);

// 动效统一从这里取参数；系统开启「减弱动态效果」时只留透明度变化
const REDUCED = matchMedia('(prefers-reduced-motion: reduce)').matches;
const EASE_OUT = 'cubic-bezier(.16,1,.3,1)';
const EASE_SPRING = 'cubic-bezier(.34,1.56,.64,1)';
// 对勾图标（不用 innerHTML，避免把字符串当标记解析）
function tickSvg() {
  const NS = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(NS, 'svg');
  const attrs = { viewBox: '0 0 12 12', width: '11', height: '11', 'aria-hidden': 'true' };
  Object.keys(attrs).forEach((k) => svg.setAttribute(k, attrs[k]));
  const p = document.createElementNS(NS, 'path');
  const d = { d: 'M2.5 6.6l2.3 2.3 4.7-5.4', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.7', 'stroke-linecap': 'round', 'stroke-linejoin': 'round' };
  Object.keys(d).forEach((k) => p.setAttribute(k, d[k]));
  svg.append(p);
  return svg;
}

// 复制到剪贴板；带按钮时只做按钮就地反馈，不再弹 toast
function copyText(text, ttl = 0, btn = null, note = '已复制') {
  if (!text) return;
  send('copy', { text, ttl });
  if (btn) { copyFeedback(btn, note); return; }
  flash(ttl ? `已复制（${ttl}s 后清空）` : '已复制');
}

// 无按钮的复制（历史值等）：不弹 toast，反馈由调用处给
function copySilent(text) {
  if (text) send('copy', { text, ttl: 0 });
}

// 复制按钮原地变对勾描线，1.5s 后还原
function copyFeedback(btn, note = '已复制') {
  if (!btn || btn.dataset.busy) return;
  btn.dataset.busy = '1';
  const old = [...btn.childNodes];
  btn.textContent = '';
  // note 为空时只留对勾（卡片右上角的小按钮没有多余宽度）
  if (note) {
    const label = document.createElement('span');
    label.textContent = note;
    btn.append(tickSvg(), label);
  } else {
    btn.append(tickSvg());
  }
  if (!REDUCED) {
    const p = btn.querySelector('path');
    if (p) p.animate([{ strokeDasharray: 12, strokeDashoffset: 12 }, { strokeDasharray: 12, strokeDashoffset: 0 }], { duration: 220, easing: EASE_OUT });
    btn.animate([{ transform: 'scale(.9)' }, { transform: 'scale(1)' }], { duration: 280, easing: EASE_SPRING });
  }
  setTimeout(() => {
    btn.textContent = '';
    btn.append(...old);
    delete btn.dataset.busy;
  }, 1500);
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

// 新页子元素每 35ms 错峰入场
function stagger(els, base = 100, step = 35) {
  [...els].forEach((el, i) => {
    if (REDUCED) {
      el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 140, delay: i * 20, fill: 'backwards' });
    } else {
      el.animate(
        [{ opacity: 0, transform: 'translateY(8px)' }, { opacity: 1, transform: 'none' }],
        { duration: 240, delay: base + i * step, easing: EASE_OUT, fill: 'backwards' },
      );
    }
  });
}

// tab 指示器：独立胶囊，位置靠 CSS transition 带过冲滑过去
function moveInd(animate = true) {
  const t = $('.tab.active');
  const ind = $('#ind');
  if (!t || !ind) return;
  const apply = () => {
    ind.style.transform = `translate(${t.offsetLeft}px,${t.offsetTop}px)`;
    ind.style.width = t.offsetWidth + 'px';
    ind.style.height = t.offsetHeight + 'px';
  };
  if (!animate || REDUCED) {
    ind.style.transition = 'none';
    apply();
    requestAnimationFrame(() => { ind.style.transition = ''; });
    return;
  }
  apply();
  const svg = t.querySelector('svg');
  if (svg) svg.animate([{ transform: 'scale(1)' }, { transform: 'scale(1.22)', offset: .45 }, { transform: 'scale(1)' }], { duration: 320, easing: EASE_SPRING });
}

function selectPane(name) {
  const next = $('#pane-' + name);
  const prev = document.querySelector('.pane.active');
  const changed = current !== name;
  current = name;
  tabs.forEach((t) => t.classList.toggle('active', t.dataset.pane === name));
  if (prev && prev !== next) {
    prev.classList.remove('active');
    prev.classList.add('leaving');
    if (REDUCED) {
      prev.classList.remove('leaving');
    } else {
      prev.animate([{ opacity: 1, transform: 'none' }, { opacity: 0, transform: 'translateY(-6px)' }], { duration: 160, easing: 'cubic-bezier(.4,0,1,1)' })
        .finished.then(() => prev.classList.remove('leaving'), () => prev.classList.remove('leaving'));
    }
  }
  panes.forEach((p) => p.classList.toggle('active', p.id === 'pane-' + name));
  if (changed) stagger(next.children);
  moveInd(changed);
  focusCurrent();
  // 切到文字识别页时，隐藏期间量不到尺寸，补一次铺图
  if (name === 'ocr') setTimeout(ocrRefit, 40);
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
  // 方向 chip 常驻：空输入时按默认“中 → 英”显示，避免操作栏左边空一块
  $('#tr-dir').textContent = t && detectTo(t) === 'en' ? '中 → 英' : '英 → 中';
}

$('#tr-go').addEventListener('click', () => translate(detectTo(trIn.value)));
trIn.addEventListener('input', updateDir);

// 输入框随内容长高（上限见 CSS max-height）
function growTr() {
  trIn.style.height = 'auto';
  trIn.style.height = Math.min(trIn.scrollHeight, 150) + 'px';
}
trIn.addEventListener('input', growTr);

// 设置面板锚在齿轮下方，缩放展开、字段错峰
$('#tr-gear').addEventListener('click', () => {
  const el = $('#tr-settings');
  const open = el.hidden;
  el.hidden = !open;
  $('#tr-gear').classList.toggle('on', open);
  if (!open) return;
  send('keyStatus');
  if (!REDUCED) {
    el.animate([{ opacity: 0, transform: 'translateY(-6px) scale(.94)' }, { opacity: 1, transform: 'none' }], { duration: 190, easing: 'cubic-bezier(.2,1.25,.4,1)' });
    stagger(el.children, 40, 25);
  }
  trBase.focus();
});

$('#tr-eye').addEventListener('click', () => {
  const show = trKey.type === 'password';
  trKey.type = show ? 'text' : 'password';
  $('#tr-eye').classList.toggle('on', show);
});

$('#tr-save').addEventListener('click', saveTrSettings);

trIn.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
    e.preventDefault();
    translate(detectTo(trIn.value));
  }
});

// 不做整块点击复制：拖选文字与复制按钮互不干扰
$('#tr-copy').addEventListener('click', (e) => {
  e.stopPropagation();
  copyText(trBuffer, 0, e.currentTarget, '');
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
  jsPane.classList.toggle('is-empty', doc === null && !jsIn.value.trim());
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
    caret.type = 'button';
    caret.textContent = '\u25be';
    caret.setAttribute('aria-label', '折叠 / 展开');
    caret.hidden = entries.length === 0;
    line.append(caret);
    const keyEl = key !== null ? keySpan() : null;
    if (keyEl) line.append(keyEl, span('jp', ': '));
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

    // 折叠：高度过渡 + 箭头弹簧旋转；整行都能点
    let clickTimer = 0;
    let lastClickAt = 0;
    let lastToggleAt = 0;
    let collapsedBefore = false;   // 上一次折叠前的状态，撤销时要还原
    let kidsAnim = null;
    const toggle = () => {
      clearTimeout(clickTimer);
      if (kidsAnim) { kidsAnim.cancel(); kidsAnim = null; }
      collapsedBefore = box.classList.contains('collapsed');
      lastToggleAt = performance.now();
      if (REDUCED) { box.classList.toggle('collapsed'); return; }
      const expand = collapsedBefore;
      if (expand) box.classList.remove('collapsed');
      const h = kids.scrollHeight;
      const anim = kids.animate(
        expand ? [{ height: '0px', opacity: 0 }, { height: h + 'px', opacity: 1 }]
          : [{ height: h + 'px', opacity: 1 }, { height: '0px', opacity: 0 }],
        { duration: expand ? 200 : 180, easing: expand ? EASE_OUT : 'cubic-bezier(.4,0,1,1)' });
      kidsAnim = anim;
      // 折叠要等动画放完才落 class；被 cancel（撤销双击）时不能再补 collapsed
      const settle = () => {
        if (kidsAnim !== anim) return;
        kidsAnim = null;
        kids.style.height = '';
        if (!expand) box.classList.add('collapsed');
      };
      anim.finished.then(settle, settle);
    };
    // 撤掉刚发生的那次折叠：双击窗口内才撤销，动画就地取消，不等它放完
    const undoToggle = () => {
      clearTimeout(clickTimer);
      if (!lastToggleAt || performance.now() - lastToggleAt > 600) return;
      lastToggleAt = 0;
      if (kidsAnim) { kidsAnim.cancel(); kidsAnim = null; }
      box.classList.toggle('collapsed', collapsedBefore);
      kids.style.height = '';
    };
    caret.addEventListener('click', (e) => {
      e.stopPropagation();
      if (e.detail > 1) return;
      toggle();
    });
    // 单击等一个双击窗口再折：{ [ : 上的双击是改键名。系统双击阈值比 180ms 大，
    // 所以第二击即使离第一击 600ms 内、折叠已经发生，也要撤回来
    line.addEventListener('click', (e) => {
      if (e.target.closest('.jk, .jed')) return;   // 键名区 / 编辑框
      const now = performance.now();
      const isDouble = e.detail > 1 || now - lastClickAt < 600;
      lastClickAt = now;
      clearTimeout(clickTimer);
      if (e.target.closest('.jp')) {
        if (!isDouble) { clickTimer = setTimeout(toggle, 180); return; }
        undoToggle();
        if (keyEl && rename) editKey(keyEl, key, rename);
        return;
      }
      if (isDouble) toggle();                      // 行内空白：双击照旧折一次
      else clickTimer = setTimeout(toggle, 180);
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

jsIn.addEventListener('input', () => {
  jsPane.classList.toggle('is-empty', doc === null && !jsIn.value.trim());
});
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

$('#js-copy').addEventListener('click', (e) => {
  const text = doc === null ? jsIn.value : JSON.stringify(doc, null, 2);
  if (text.trim()) copyText(text, 0, e.currentTarget);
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

// 字符逐位解码
function scrambleText(el, target, dur = 380) {
  if (REDUCED) { el.textContent = target; return; }
  const pool = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%^&*()-_=+';
  const t0 = performance.now();
  const n = Math.max(target.length, 1);
  (function frame(now) {
    const p = Math.min(1, (now - t0) / dur);
    let out = '';
    for (let i = 0; i < target.length; i++) {
      const lp = p * 1.6 - (i / n) * 0.6;
      out += lp >= 1 ? target[i] : (lp <= 0 ? '' : pool[Math.floor(Math.random() * pool.length)]);
    }
    el.textContent = out;
    if (p < 1) requestAnimationFrame(frame);
  })(t0);
}

function regenPassword(animate = true) {
  const o = pwOptions();
  $('#pw-lenv').textContent = o.length;
  const pw = makePassword(o);
  if (animate) scrambleText(pwOut, pw);
  else pwOut.textContent = pw;
  if (animate && !REDUCED) {
    pwOut.animate([{ borderColor: 'rgba(122,162,255,.7)' }, { borderColor: 'rgba(255,255,255,.08)' }], { duration: 520, easing: 'ease-out' });
  }
}

// 滑块轨道填充到当前值
const pwLen = $('#pw-len');
function fillPwLen() {
  const p = ((pwLen.value - pwLen.min) / (pwLen.max - pwLen.min)) * 100;
  pwLen.style.setProperty('--p', p + '%');
}
pwLen.addEventListener('input', () => {
  fillPwLen();
  regenPassword();
  if (!REDUCED) {
    $('#pw-lenv').animate([{ transform: 'translateY(-4px)', opacity: .3 }, { transform: 'none', opacity: 1 }], { duration: 160, easing: EASE_OUT });
  }
});

['#pw-lower', '#pw-upper', '#pw-digits', '#pw-symbols', '#pw-noamb']
  .forEach((sel) => $(sel).addEventListener('input', () => regenPassword()));

$('#pw-gen').addEventListener('click', () => regenPassword());
$('#pw-copy').addEventListener('click', (e) => copyText(pwOut.textContent, 30, e.currentTarget, '30s 后清空'));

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

let lastResult = null;

function showResult(text, cls) {
  calcOut.className = cls;
  calcOut.textContent = text;
}

function updateCalc() {
  const raw = calcIn.value;
  if (!raw.trim()) {
    lastResult = '';
    showResult('输入算式，回车复制结果', 'calc-out idle');
    return;
  }
  try {
    const v = calc(raw);
    const shown = fmtNumber(v);
    if (shown === lastResult) return;
    lastResult = shown;
    showResult(shown, 'calc-out' + (shown.length > 12 ? ' long' : ''));
    if (!REDUCED) {
      calcOut.animate(
        [{ opacity: 0, transform: 'translateY(10px)', filter: 'blur(6px)' }, { opacity: 1, transform: 'none', filter: 'blur(0)' }],
        { duration: 220, easing: EASE_OUT },
      );
    }
  } catch (e) {
    lastResult = null;
    showResult(e.message, 'calc-out error');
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
    renderHistory(true);
    if (!REDUCED) {
      calcOut.animate([{ transform: 'scale(1.07)' }, { transform: 'scale(1)' }], { duration: 300, easing: EASE_SPRING });
    }
  } catch { /* 出错时回车不做事 */ }
}

function renderHistory(animate = false) {
  calcHist.innerHTML = '';
  const rows = [];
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
      copySilent(h.val);
      // 行内自己给反馈：轻弹一下，不弹 toast
      if (!REDUCED) b.animate([{ transform: 'scale(1)' }, { transform: 'scale(1.12)' }, { transform: 'scale(1)' }], { duration: 220, easing: EASE_SPRING });
    });
    row.append(a, b);
    row.addEventListener('click', () => {
      calcIn.value = h.expr;
      updateCalc();
      calcIn.focus();
    });
    calcHist.append(row);
    rows.push(row);
  });
  // 新行从顶部撑开
  if (animate && rows[0] && !REDUCED) {
    const row = rows[0];
    const h = row.scrollHeight;
    row.style.overflow = 'hidden';
    row.animate([{ height: '0px', opacity: 0, transform: 'translateY(-10px)' }, { height: h + 'px', opacity: 1, transform: 'none' }], { duration: 260, easing: EASE_OUT })
      .finished.then(() => { row.style.height = ''; row.style.overflow = ''; }, () => { row.style.height = ''; row.style.overflow = ''; });
  }
}

calcIn.addEventListener('input', updateCalc);
calcIn.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') { e.preventDefault(); commitCalc(); }
});

const ocrOut = $('#ocr-out');
const ocrPane = $('#pane-ocr');
const ocrImg = $('#ocr-img');
const ocrStage = $('#ocr-img-wrap');

let ocrT0 = 0;
let zScale = 1, zTx = 0, zTy = 0, zFit = 1;

// 有图或已有识别结果时收起投放区
function syncOcrEmpty() {
  ocrPane.classList.toggle('is-empty', ocrImg.hidden && !ocrOut.value.trim());
}

// ── 左图：整图铺满作为最小缩放，滚轮以光标为锚放大，拖动平移 ──
function zApply() {
  ocrImg.style.transform = `translate(${zTx}px, ${zTy}px) scale(${zScale})`;
}

function ocrFit() {
  const w = ocrStage.clientWidth, h = ocrStage.clientHeight;
  const nw = ocrImg.naturalWidth, nh = ocrImg.naturalHeight;
  if (!w || !h || !nw || !nh) return;
  zFit = Math.min(w / nw, h / nh);
  zScale = zFit;
  zTx = (w - nw * zFit) / 2;
  zTy = (h - nh * zFit) / 2;
  zApply();
}

// 页隐藏时量不到尺寸，切回来要重新铺一次
function ocrRefit() {
  if (!ocrImg.hidden && ocrImg.naturalWidth) ocrFit();
}

// ── 换行：默认不换行（长行横向滚动），点按钮才软折行 ──
const ocrWrapBtn = $('#ocr-wrap');
function setOcrWrap(on) {
  ocrOut.wrap = on ? 'soft' : 'off';
  ocrPane.classList.toggle('wrap', on);
  ocrWrapBtn.classList.toggle('on', on);
  ocrWrapBtn.setAttribute('aria-pressed', String(on));
}
ocrWrapBtn.addEventListener('click', () => setOcrWrap(!ocrPane.classList.contains('wrap')));
setOcrWrap(false);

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
    syncOcrEmpty();
    $('#ocr-hint').textContent = '识别中…';
    ocrT0 = performance.now();
    send('ocr', { image: b64 });
    if (ocrImg.complete && ocrImg.naturalWidth) requestAnimationFrame(ocrFit);
    else ocrImg.onload = () => requestAnimationFrame(ocrFit);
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

ocrOut.addEventListener('input', syncOcrEmpty);
$('#ocr-copy').addEventListener('click', (e) => {
  if (ocrOut.value.trim()) copyText(ocrOut.value, 0, e.currentTarget);
});
ocrOut.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') {
    e.preventDefault();
    if (ocrOut.value.trim()) copyText(ocrOut.value);
  }
});

ocrStage.addEventListener('wheel', (e) => {
  e.preventDefault();
  const r = ocrStage.getBoundingClientRect();
  const mx = e.clientX - r.left, my = e.clientY - r.top;
  const next = Math.min(zFit * 8, Math.max(zFit, zScale * (e.deltaY < 0 ? 1.15 : 1 / 1.15)));
  zTx = mx - (mx - zTx) * (next / zScale);
  zTy = my - (my - zTy) * (next / zScale);
  zScale = next;
  zApply();
}, { passive: false });

let zDrag = null;
ocrStage.addEventListener('pointerdown', (e) => {
  zDrag = { x: e.clientX, y: e.clientY, tx: zTx, ty: zTy };
  ocrStage.setPointerCapture(e.pointerId);
  ocrStage.classList.add('drag');
});
ocrStage.addEventListener('pointermove', (e) => {
  if (!zDrag) return;
  zTx = zDrag.tx + e.clientX - zDrag.x;
  zTy = zDrag.ty + e.clientY - zDrag.y;
  zApply();
});
for (const t of ['pointerup', 'pointercancel']) {
  ocrStage.addEventListener(t, () => { zDrag = null; ocrStage.classList.remove('drag'); });
}
ocrStage.addEventListener('dblclick', ocrFit);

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
      syncOcrEmpty();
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
updateDir();
growTr();
fillPwLen();
regenPassword(false);
renderHistory();
syncOcrEmpty();
// 首帧后再对指示器，等字体和布局稳定
moveInd(false);
requestAnimationFrame(() => moveInd(false));
window.addEventListener('resize', () => moveInd(false));
setTimeout(focusCurrent, 120);
