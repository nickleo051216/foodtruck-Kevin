// 本機測試：node n8n/format-notification.test.js
const assert = require('assert');
const { formatNotification } = require('./format-notification.js');
const base = { org_slug: 'test-market', org_name: '測試市集', venue: '測試公園', slot: '晚場', time_text: '12/4 17:00–21:00' };
const kinds = {
  offer: { ...base, offer_expires_text: '12/1 15:47' },
  offer_auto_confirmed: base, offer_expired: base,
  session_cancelled: { ...base, note: '颱風停班' },
  truck_reviewed: { org_slug: 'test-market', org_name: '測試市集', truck_name: '測試二號車', result: 'active' },
  reminder: { ...base, truck_name: 'Nick 測試車' },
};
let n = 0;
for (const [kind, payload] of Object.entries(kinds)) {
  const out = formatNotification({ id: 42, kind, line_user_id: 'U' + 'a'.repeat(32), payload });
  const m = out.body.messages[0];
  assert.strictEqual(out.body.to, 'U' + 'a'.repeat(32));
  assert.strictEqual(out.retryKey, '00000000-0000-4000-8000-000000000042');
  assert.match(out.retryKey, /^[0-9a-f-]{36}$/);
  assert.strictEqual(m.type, 'template');
  assert.ok(m.template.text.length <= 160, kind + ' 超過 160 字');
  assert.ok(m.template.actions[0].label.length <= 20);
  assert.strictEqual(m.template.actions[0].uri, 'https://liff.line.me/2010274155-Q5Mi8MQB?mode=real&org=test-market');
  console.log(`✓ ${kind}\n  ${m.template.text.replace(/\n/g, '\n  ')}\n  [${m.template.actions[0].label}]`);
  n++;
}
// 退回的審核
const rej = formatNotification({ id: 7, kind: 'truck_reviewed', line_user_id: 'U1', payload: { truck_name: 'X', result: 'rejected', note: '請補車牌' } });
assert.match(rej.body.messages[0].template.text, /未通過審核\n原因：請補車牌/); n++;
// 太長 → 改純文字
const long = formatNotification({ id: 8, kind: 'session_cancelled', line_user_id: 'U1', payload: { ...base, note: '很長'.repeat(100) } });
assert.strictEqual(long.body.messages[0].type, 'text'); n++;
// 沒有 LINE userId
assert.strictEqual(formatNotification({ id: 9, kind: 'reminder', line_user_id: null, payload: base }).to, null); n++;
console.log(`\n${n} 項全部通過`);
