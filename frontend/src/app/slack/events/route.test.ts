import { createHmac } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));

const after = vi.fn();
vi.mock("next/server", () => ({ after: (fn: () => unknown) => after(fn) }));
const answerMention = vi.fn();
vi.mock("@/lib/slack/bot", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/slack/bot")>()),
  answerMention: (...args: unknown[]) => answerMention(...args),
}));
vi.mock("@/lib/server/api", () => ({ apiFetch: vi.fn() }));

const { POST } = await import("./route");

const secret = "test-signing-secret";
function slackRequest(
  payload: unknown,
  { headers = {}, signWith = secret }: { headers?: Record<string, string>; signWith?: string } = {},
) {
  const body = JSON.stringify(payload);
  const ts = String(Math.floor(Date.now() / 1000));
  const signature = `v0=${createHmac("sha256", signWith).update(`v0:${ts}:${body}`).digest("hex")}`;
  return new Request("http://localhost/slack/events", {
    method: "POST",
    headers: { "x-slack-request-timestamp": ts, "x-slack-signature": signature, ...headers },
    body,
  });
}
const mentionPayload = (channel = "C123") => ({
  type: "event_callback",
  event: { type: "app_mention", channel, user: "U1", text: "<@UBOT> 今月の売上は？", ts: "1.0" },
});

describe("POST /slack/events", () => {
  beforeEach(() => {
    vi.stubEnv("SLACK_SIGNING_SECRET", secret);
    vi.stubEnv("SLACK_BOT_CHANNEL_ID", "C123");
    answerMention.mockResolvedValue(undefined);
  });
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.clearAllMocks();
  });

  it("Signing Secret を設定していない環境では 404（受け口が無いものとして扱う）", async () => {
    vi.stubEnv("SLACK_SIGNING_SECRET", "");
    const res = await POST(slackRequest(mentionPayload()));
    expect(res.status).toBe(404);
  });

  it("署名が合わなければ 401 で、何もしない", async () => {
    const res = await POST(slackRequest(mentionPayload(), { signWith: "other" }));
    expect(res.status).toBe(401);
    expect(after).not.toHaveBeenCalled();
  });

  it("Request URL の確認には challenge を返す", async () => {
    const res = await POST(slackRequest({ type: "url_verification", challenge: "abc" }));
    expect(await res.json()).toEqual({ challenge: "abc" });
  });

  it("決めたチャンネルのメンションは、すぐ 200 を返してから答える", async () => {
    const res = await POST(slackRequest(mentionPayload()));
    expect(res.status).toBe(200);
    expect(after).toHaveBeenCalledTimes(1);
    await after.mock.calls[0][0]();
    expect(answerMention).toHaveBeenCalledWith(expect.objectContaining({ channel: "C123", text: "<@UBOT> 今月の売上は？" }));
  });

  it("ほかのチャンネルのメンションには答えない", async () => {
    const res = await POST(slackRequest(mentionPayload("C999")));
    expect(res.status).toBe(200);
    expect(after).not.toHaveBeenCalled();
  });

  it("Slack の再送には答えない（二重に答えない）", async () => {
    const res = await POST(slackRequest(mentionPayload(), { headers: { "x-slack-retry-num": "1" } }));
    expect(res.status).toBe(200);
    expect(after).not.toHaveBeenCalled();
  });

  it("返信に失敗しても例外を外に出さない", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    answerMention.mockRejectedValue(new Error("Slack に送れない"));
    await POST(slackRequest(mentionPayload()));
    await expect(after.mock.calls[0][0]()).resolves.toBeUndefined();
    expect(console.error).toHaveBeenCalled();
  });
});
