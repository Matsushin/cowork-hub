import { after } from "next/server";
import { answerMention, shouldHandle, type SlackMention } from "@/lib/slack/bot";
import { isSlackRequest } from "@/lib/slack/verify";

// Slack の Events API の受け口（docs/ai/05_Slackボット.md）。Basic 認証の対象外（proxy.ts）なので、Slack の署名で確かめる。
// Slack は3秒以内に 200 が返らないと再送するので、すぐに 200 を返し、答えは after() で返信する
type Payload =
  { type: "url_verification"; challenge: string } | { type: "event_callback"; event: SlackMention | { type: string } };

export async function POST(request: Request) {
  const secret = process.env.SLACK_SIGNING_SECRET;
  // 設定していない環境（ローカル・Slack ボットを使わない本番）では、無いものとして扱う
  if (!secret) return new Response("Not Found", { status: 404 });

  const body = await request.text();
  const ok = isSlackRequest({
    body,
    timestamp: request.headers.get("x-slack-request-timestamp"),
    signature: request.headers.get("x-slack-signature"),
    secret,
  });
  if (!ok) return new Response("invalid signature", { status: 401 });

  let payload: Payload;
  try {
    payload = JSON.parse(body) as Payload;
  } catch {
    return new Response("bad request", { status: 400 });
  }

  // Slack の App の設定画面で Request URL を登録するときの確認
  if (payload.type === "url_verification") return Response.json({ challenge: payload.challenge });

  // 再送は無視する（最初の1回で答えている。二重に答えて回数と料金を使わないため）
  if (request.headers.get("x-slack-retry-num")) return new Response(null, { status: 200 });

  if (payload.type === "event_callback" && payload.event.type === "app_mention") {
    const event = payload.event as SlackMention;
    if (shouldHandle(event, process.env.SLACK_BOT_CHANNEL_ID))
      after(() =>
        answerMention(event).catch((e) => {
          console.error("Slack ボット：返信できませんでした", e);
        }),
      );
  }
  return new Response(null, { status: 200 });
}
