import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api-error";

vi.mock("server-only", () => ({}));

const runAnalyticsAssistant = vi.fn();
vi.mock("@/lib/ai/analytics/assistant", () => ({
  runAnalyticsAssistant: (...args: unknown[]) => runAnalyticsAssistant(...args),
}));
const postReply = vi.fn();
const updateMessage = vi.fn();
vi.mock("./client", () => ({
  postReply: (...args: unknown[]) => postReply(...args),
  updateMessage: (...args: unknown[]) => updateMessage(...args),
}));
vi.mock("@/lib/server/api", () => ({ apiFetch: vi.fn() }));

const { AiLimitError, AiUnavailableError } = await import("@/lib/ai/run");
const { answerMention, formatReply, questionFrom, shouldHandle } = await import("./bot");

const mention = (over: Record<string, unknown> = {}) => ({
  type: "app_mention" as const,
  channel: "C123",
  user: "U999",
  text: "<@UBOT> 今月の新しい会員は何人？",
  ts: "1790000000.000100",
  ...over,
});

const result = {
  kind: "answer",
  message: "今月の新しい会員は3人です。",
  figures: [
    { label: "今月の新しい会員", value: 3, unit: "人", verified: true },
    { label: "今月の売上", value: 123456, unit: "円", verified: false },
  ],
  unverifiedInMessage: [],
  sources: [{ label: "会員数（今月）" }],
  calls: ["/admin/stats/members"],
};

describe("shouldHandle", () => {
  it("決めたチャンネルの人の発言だけに答える", () => {
    expect(shouldHandle(mention(), "C123")).toBe(true);
    expect(shouldHandle(mention({ channel: "C456" }), "C123")).toBe(false);
    expect(shouldHandle(mention({ bot_id: "B1" }), "C123")).toBe(false);
  });

  it("チャンネルを設定していなければ答えない", () => {
    expect(shouldHandle(mention(), undefined)).toBe(false);
  });
});

describe("questionFrom", () => {
  it("メンションを取り除く", () => {
    expect(questionFrom("<@UBOT>  先月の売上は？ <@U2>")).toBe("先月の売上は？");
  });
});

describe("formatReply", () => {
  it("数字に照らし合わせの結果を付け、使ったデータを添える", () => {
    const text = formatReply({ ...result, figures: result.figures as never });
    expect(text).toContain("今月の新しい会員は3人です。");
    expect(text).toContain("• 今月の新しい会員：3人　✓ 集計の結果と一致");
    expect(text).toContain("• 今月の売上：123,456円　⚠ 集計の結果と照らし合わせられません");
    expect(text).toContain("_使ったデータ：会員数（今月）_");
  });

  it("文中の照らし合わせられない数字を知らせる", () => {
    const text = formatReply({ message: "約5割です", figures: [], unverifiedInMessage: ["5"], sources: [] });
    expect(text).toContain("⚠ 文中の数字（5）");
    expect(text).not.toContain("主な数字");
  });
});

describe("answerMention", () => {
  beforeEach(() => {
    vi.stubEnv("SLACK_BOT_API_TOKEN", "bot-token");
    postReply.mockResolvedValue("1790000001.000200");
    updateMessage.mockResolvedValue(undefined);
    vi.spyOn(console, "error").mockImplementation(() => {});
    vi.spyOn(console, "warn").mockImplementation(() => {});
  });
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.clearAllMocks();
  });

  it("「調べています」をスレッドに返し、答えに書き換える", async () => {
    runAnalyticsAssistant.mockResolvedValue(result);
    await answerMention(mention());

    expect(postReply).toHaveBeenCalledWith({ channel: "C123", threadTs: "1790000000.000100", text: "集計を調べています…" });
    expect(runAnalyticsAssistant).toHaveBeenCalledWith(expect.objectContaining({ question: "今月の新しい会員は何人？" }));
    expect(updateMessage).toHaveBeenCalledWith(
      expect.objectContaining({ channel: "C123", ts: "1790000001.000200", text: expect.stringContaining("3人です") }),
    );
  });

  it("スレッドの中で聞かれたら、そのスレッドに返す", async () => {
    runAnalyticsAssistant.mockResolvedValue(result);
    await answerMention(mention({ ts: "2.0", thread_ts: "1.0" }));
    expect(postReply).toHaveBeenCalledWith(expect.objectContaining({ threadTs: "1.0" }));
  });

  it("Rails はボット専用のトークンで呼ぶ（Cookie を使わない）", async () => {
    const api = vi.fn().mockResolvedValue({});
    runAnalyticsAssistant.mockImplementation(async ({ api: botApi }) => {
      await botApi("/admin/stats/members?month=2026-11");
      return result;
    });
    await answerMention(mention(), { api });
    expect(api).toHaveBeenCalledWith("/admin/stats/members?month=2026-11", { token: "bot-token" });
  });

  it("質問が空なら、AI を呼ばずに例を返す", async () => {
    await answerMention(mention({ text: "<@UBOT>" }));
    expect(runAnalyticsAssistant).not.toHaveBeenCalled();
    expect(postReply).toHaveBeenCalledWith(expect.objectContaining({ text: expect.stringContaining("質問を入力してください") }));
  });

  it("トークンを設定していなければ、AI を呼ばずに知らせる", async () => {
    vi.stubEnv("SLACK_BOT_API_TOKEN", "");
    await answerMention(mention());
    expect(runAnalyticsAssistant).not.toHaveBeenCalled();
    expect(updateMessage).toHaveBeenCalledWith(
      expect.objectContaining({ text: expect.stringContaining("設定が終わっていない") }),
    );
  });

  it("1日の上限に達したら、その旨を返す", async () => {
    runAnalyticsAssistant.mockRejectedValue(new AiLimitError("今日の AI の利用回数の上限に達しました"));
    await answerMention(mention());
    expect(updateMessage).toHaveBeenCalledWith(
      expect.objectContaining({ text: expect.stringContaining("チャンネル全体で1日分を共有") }),
    );
  });

  it("AI が使えないときは管理画面へ案内する", async () => {
    runAnalyticsAssistant.mockRejectedValue(new AiUnavailableError("x"));
    await answerMention(mention());
    expect(updateMessage).toHaveBeenCalledWith(expect.objectContaining({ text: expect.stringContaining("今使えません") }));
  });

  it("トークンが無効なら、ログに残して決まった文を返す", async () => {
    runAnalyticsAssistant.mockRejectedValue(new ApiError(401, "ログインしてください"));
    await answerMention(mention());
    expect(console.error).toHaveBeenCalledWith(expect.stringContaining("SLACK_BOT_API_TOKEN"));
    expect(updateMessage).toHaveBeenCalledWith(
      expect.objectContaining({ text: expect.stringContaining("うまくお答えできません") }),
    );
  });
});
