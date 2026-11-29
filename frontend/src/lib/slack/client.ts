import "server-only";

/** Slack の Web API（chat.postMessage・chat.update）を呼ぶ。Bot Token のスコープは chat:write だけ */
async function call(method: string, body: Record<string, unknown>): Promise<{ ts?: string }> {
  const token = process.env.SLACK_BOT_TOKEN;
  if (!token) throw new Error("環境変数 SLACK_BOT_TOKEN が設定されていません");
  const res = await fetch(`https://slack.com/api/${method}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json; charset=utf-8" },
    body: JSON.stringify(body),
  });
  // Slack はエラーでも 200 を返し、本文の ok で失敗を知らせる
  const data = (await res.json().catch(() => ({}))) as { ok?: boolean; error?: string; ts?: string };
  if (!res.ok || !data.ok) throw new Error(`Slack の ${method} に失敗しました（${data.error ?? res.status}）`);
  return data;
}

/** スレッドに返信する。返したメッセージの ts（あとで書き換えるため）を返す */
export async function postReply({ channel, threadTs, text }: { channel: string; threadTs: string; text: string }) {
  const { ts } = await call("chat.postMessage", { channel, thread_ts: threadTs, text, unfurl_links: false });
  return ts;
}

/** 送ったメッセージを書き換える（「調べています」を答えに差し替える） */
export async function updateMessage({ channel, ts, text }: { channel: string; ts: string; text: string }) {
  await call("chat.update", { channel, ts, text });
}
