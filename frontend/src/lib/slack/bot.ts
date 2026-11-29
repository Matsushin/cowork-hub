import "server-only";
import { runAnalyticsAssistant, type AnalyticsAssistantResult } from "@/lib/ai/analytics/assistant";
import { analyticsQuestionSchema, formatFigure } from "@/lib/ai/analytics/schema";
import { AiLimitError, AiUnavailableError } from "@/lib/ai/run";
import { ApiError } from "@/lib/api-error";
import { apiFetch } from "@/lib/server/api";
import { postReply, updateMessage } from "./client";

// Slack ボット（docs/ai/05_Slackボット.md）：#ee-office で @メンションされた質問に、分析アシスタントで答える。
// 道具・照らし合わせ・利用記録は管理画面の分析アシスタントと同じ。Rails は Slack ボット専用の管理者のトークンで呼ぶ

/** Slack の Events API で届く app_mention イベント（使う項目だけ） */
export type SlackMention = {
  type: "app_mention";
  channel: string;
  user?: string;
  bot_id?: string;
  text: string;
  ts: string;
  thread_ts?: string;
};

const FALLBACK = "うまくお答えできませんでした。時間をおいてもう一度お試しいただくか、管理画面の「売上」をご覧ください。";

/** 答える対象か。決めたチャンネル以外と、ボット（自分を含む）の発言には反応しない */
export function shouldHandle(event: SlackMention, channelId: string | undefined): boolean {
  return !!channelId && event.channel === channelId && !event.bot_id;
}

/** 本文からメンション（<@U123>）を取り除いて、質問の文にする */
export function questionFrom(text: string): string {
  return text.replace(/<@[A-Z0-9]+>/g, "").trim();
}

/** 分析アシスタントの結果を Slack の文（mrkdwn）にする。数字には照らし合わせの結果を付ける */
export function formatReply(r: Pick<AnalyticsAssistantResult, "message" | "figures" | "unverifiedInMessage" | "sources">) {
  const lines = [r.message];
  if (r.figures.length > 0) {
    lines.push("", "*主な数字*");
    for (const f of r.figures)
      lines.push(
        `• ${f.label}：${formatFigure(f)}　${f.verified ? "✓ 集計の結果と一致" : "⚠ 集計の結果と照らし合わせられません"}`,
      );
  }
  if (r.unverifiedInMessage.length > 0)
    lines.push(
      "",
      `⚠ 文中の数字（${r.unverifiedInMessage.join("・")}）は集計の結果と照らし合わせられませんでした。管理画面で確かめてください。`,
    );
  if (r.sources.length > 0) lines.push("", `_使ったデータ：${r.sources.map((s) => s.label).join("、")}_`);
  return lines.join("\n");
}

/** 質問に答えて、スレッドに返信する。時間がかかるので、先に「調べています」と返してから書き換える */
export async function answerMention(event: SlackMention, { api = apiFetch }: { api?: typeof apiFetch } = {}) {
  const channel = event.channel;
  const threadTs = event.thread_ts ?? event.ts;

  const parsed = analyticsQuestionSchema.safeParse(questionFrom(event.text));
  if (!parsed.success) {
    await postReply({
      channel,
      threadTs,
      text: `${parsed.error.issues[0]?.message ?? "質問を読み取れませんでした"}（例：@ee-office 今月の新しい会員は何人？）`,
    });
    return;
  }

  const placeholder = await postReply({ channel, threadTs, text: "集計を調べています…" });
  const reply = async (text: string) =>
    placeholder ? updateMessage({ channel, ts: placeholder, text }) : postReply({ channel, threadTs, text });

  const token = process.env.SLACK_BOT_API_TOKEN;
  if (!token) {
    console.error("Slack ボット：環境変数 SLACK_BOT_API_TOKEN が設定されていません");
    await reply("Slack ボットの設定が終わっていないため、今はお答えできません。");
    return;
  }
  const botApi = ((path, options) => api(path, { ...options, token })) as typeof apiFetch;

  try {
    const r = await runAnalyticsAssistant({ question: parsed.data, api: botApi });
    if (r.unverifiedInMessage.length > 0 || r.figures.some((f) => !f.verified))
      console.warn("Slack ボット：照らし合わせられない数字", { calls: r.calls, unverified: r.unverifiedInMessage });
    await reply(formatReply(r));
  } catch (e) {
    if (e instanceof AiUnavailableError) return reply("AI 機能は今使えません。管理画面の「売上」をご覧ください。");
    if (e instanceof AiLimitError) return reply(`${e.message}（Slack ボットの回数は、チャンネル全体で1日分を共有しています）`);
    if (e instanceof ApiError && e.status === 401)
      console.error("Slack ボット：Rails のトークンが無効です（SLACK_BOT_API_TOKEN を作り直してください）");
    else console.error("Slack ボットでエラー", e);
    await reply(FALLBACK);
  }
}
