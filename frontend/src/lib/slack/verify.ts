import "server-only";
import { createHmac, timingSafeEqual } from "node:crypto";

/** Slack が付ける時刻がこれより古いリクエストは受け付けない（同じリクエストの使い回しを防ぐ） */
const MAX_AGE_SECONDS = 5 * 60;

/**
 * Slack から届いたリクエストか確かめる（https://api.slack.com/authentication/verifying-requests-from-slack）。
 * 本文（加工前の文字列）と時刻を Signing Secret で HMAC-SHA256 にし、X-Slack-Signature と比べる
 */
export function isSlackRequest({
  body,
  timestamp,
  signature,
  secret,
  now = Date.now(),
}: {
  body: string;
  timestamp: string | null;
  signature: string | null;
  secret: string;
  now?: number;
}): boolean {
  if (!timestamp || !signature || !/^\d+$/.test(timestamp)) return false;
  if (Math.abs(now / 1000 - Number(timestamp)) > MAX_AGE_SECONDS) return false;

  const expected = `v0=${createHmac("sha256", secret).update(`v0:${timestamp}:${body}`).digest("hex")}`;
  const a = Buffer.from(expected);
  const b = Buffer.from(signature);
  return a.length === b.length && timingSafeEqual(a, b);
}
