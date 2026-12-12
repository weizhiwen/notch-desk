// 对比页 diff 的自检：node scripts/check-diff.mjs
// 没有测试框架，直接从 app.js 里取出纯函数块跑断言。
import { readFileSync } from 'node:fs';
import assert from 'node:assert';
import vm from 'node:vm';

const src = readFileSync(new URL('../Resources/ui/app.js', import.meta.url), 'utf8');
const from = src.indexOf('const dfLines');
const to = src.indexOf('// 两栏行高固定');
assert.ok(from > 0 && to > from, 'app.js 结构变了，取不出 diff 函数块');
// 纯函数块就地求值：app.js 是经典脚本（被原生逐字内联），没有 export 可引
const { diffOps, diffRows } = vm.runInNewContext(`(() => { ${src.slice(from, to)}; return { diffOps, diffRows }; })()`);

const lines = (t) => t.split('\n');
const eqs = (ops) => ops.filter((o) => o.t === 'eq');
const dels = (ops) => ops.filter((o) => o.t === 'del').map((o) => o.l);
const ins = (ops) => ops.filter((o) => o.t === 'ins').map((o) => o.r);

// 1. 完全相同 → 全 eq
{
  const ops = diffOps(lines('a\nb\nc'), lines('a\nb\nc'));
  assert.strictEqual(eqs(ops).length, 3);
  assert.strictEqual(dels(ops).length + ins(ops).length, 0);
}

// 2. 尾部相同行必须回到原文（两边长度不同时，尾巴的下标不能串）
{
  const a = lines('alpha\nbeta\ngamma\ndelta\nepsilon');
  const b = lines('alpha\nbeta changed\ngamma\nnew one\nnew two\ndelta\nepsilon');
  const rows = diffRows(diffOps(a, b));
  // 跨 realm 的对象不能用 deepStrictEqual，统一比 JSON
  assert.strictEqual(JSON.stringify(rows.slice(-2).map((r) => [r.t, r.l, r.r])),
    JSON.stringify([['eq', 'delta', 'delta'], ['eq', 'epsilon', 'epsilon']]));
  assert.strictEqual(JSON.stringify(dels(diffOps(a, b))), JSON.stringify(['beta']));
  assert.strictEqual(JSON.stringify(ins(diffOps(a, b))), JSON.stringify(['beta changed', 'new one', 'new two']));
}

// 3. 变更块两侧行数不等时按行配对，少的一侧留 pad
{
  const rows = diffRows(diffOps(lines('x'), lines('x\np\nq')));
  assert.strictEqual(JSON.stringify(rows.map((r) => r.t)), JSON.stringify(['eq', 'chg', 'chg']));
  assert.strictEqual(rows[1].l, undefined);
  assert.strictEqual(rows[1].r, 'p');
}

// 4. ops 能还原两侧原文
{
  const a = 'const a = 1;\nconst b = 2;\nreturn a;';
  const b = 'const a = 1;\nconst b = 3;\nconst c = 4;\nreturn a;';
  const ops = diffOps(lines(a), lines(b));
  assert.strictEqual(ops.filter((o) => o.t !== 'ins').map((o) => o.l).join('\n'), a);
  assert.strictEqual(ops.filter((o) => o.t !== 'del').map((o) => o.r).join('\n'), b);
}

console.log('check-diff: 4 组断言通过');
