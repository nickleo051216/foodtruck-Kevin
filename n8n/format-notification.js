// =====================================================================
// 把一筆「待發推播」(notification_outbox) 轉成 LINE Messaging API 的 push 內容
// 這段程式會原封不動貼進 n8n 的 Code 節點；本機測試：node n8n/format-notification.test.js
// =====================================================================
const LIFF_ID = '2010274155-Q5Mi8MQB';   // 車主端 LIFF（Food-car）

function formatNotification(row) {
  const p = row.payload || {};
  const url = `https://liff.line.me/${LIFF_ID}?mode=real&org=${encodeURIComponent(p.org_slug || '')}`;
  const where = [p.venue, p.slot].filter(Boolean).join(' ');
  const when = p.time_text || '';
  const org = p.org_name ? `【${p.org_name}】` : '';
  let text, label = '打開排班';
  switch (row.kind) {
    case 'offer':
      text = `🎉 ${org}遞補成功！\n${when} ${where} 有空位了\n請在 ${p.offer_expires_text || '30 分鐘內'} 前按「確認」，逾時會讓給下一位`;
      label = '立即確認';
      break;
    case 'offer_auto_confirmed':
      text = `✅ ${org}已幫您遞補\n${when} ${where}\n記得準時出攤！`;
      break;
    case 'offer_expired':
      text = `⏰ ${org}遞補保留時間已過\n${when} ${where} 的名額已讓給下一位`;
      break;
    case 'session_cancelled':
      text = `☔ ${org}場次取消通知\n${when} ${where} 已取消${p.note ? `\n原因：${p.note}` : ''}`;
      break;
    case 'truck_reviewed':
      text = p.result === 'active'
        ? `✅ ${org}「${p.truck_name || '您的車'}」已通過審核，現在可以登記場次了`
        : `⚠️ ${org}「${p.truck_name || '您的車'}」未通過審核${p.note ? `\n原因：${p.note}` : ''}`;
      break;
    case 'reminder':
      text = `📍 ${org}明日出攤提醒\n${when} ${where}${p.truck_name ? `\n車輛：${p.truck_name}` : ''}\n記得準時到場拍照報到`;
      break;
    default:
      text = `${org}您有一則新通知`;
  }
  // 按鈕樣板的文字上限 160 字；超過就改送純文字＋連結
  const messages = text.length <= 160
    ? [{ type: 'template', altText: text.slice(0, 400),
         template: { type: 'buttons', text, actions: [{ type: 'uri', label, uri: url }] } }]
    : [{ type: 'text', text: `${text}\n${url}` }];
  // X-Line-Retry-Key：同一筆通知重試時用同一把鑰匙，LINE 不會重複送達（必須是 UUID 格式）
  const retryKey = `00000000-0000-4000-8000-${String(row.id).padStart(12, '0')}`;
  return { id: row.id, to: row.line_user_id || null, retryKey, body: { to: row.line_user_id, messages } };
}

if (typeof module !== 'undefined') module.exports = { formatNotification };
