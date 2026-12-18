import { describe, expect, it } from "vitest";
import { readAiStream, streamAi, toChunk, toolLabel, type AiStreamChunk } from "./progress";

describe("toolLabel", () => {
  it("道具の名前を画面の文にする。知らない道具は名前を出さない", () => {
    expect(toolLabel("get_availability")).toBe("空き状況を確かめています");
    expect(toolLabel("search_rules")).toBe("ご利用ルールを検索しています");
    expect(toolLabel("drop_table")).toBe("調べています");
  });
});

describe("toChunk", () => {
  it("文の続きは、流してよい機能のときだけ送る", () => {
    expect(toChunk({ type: "text", text: "予約は" }, { streamText: true })).toEqual({ type: "text", text: "予約は" });
    expect(toChunk({ type: "text", text: '{"kind"' }, { streamText: false })).toBeNull();
  });

  it("次の呼び出しの始まりは reset、道具は step にする", () => {
    expect(toChunk({ type: "turn" }, { streamText: false })).toEqual({ type: "reset" });
    expect(toChunk({ type: "tool", name: "get_sales" }, { streamText: false })).toEqual({
      type: "step",
      label: "売上を集計しています",
    });
  });
});

describe("streamAi と readAiStream", () => {
  it("途中の知らせを順に届け、最後の結果を返す", async () => {
    const stream = streamAi<{ ok: boolean }>(async (send) => {
      send({ type: "step", label: "拠点を検索しています" });
      send({ type: "text", text: "a" });
      return { ok: true };
    });
    const seen: AiStreamChunk<unknown>[] = [];
    const result = await readAiStream(stream, (c) => seen.push(c));
    expect(seen).toEqual([
      { type: "step", label: "拠点を検索しています" },
      { type: "text", text: "a" },
    ]);
    expect(result).toEqual({ ok: true });
  });

  it("処理が想定外の例外を投げたら、ストリームをエラーで終える（画面が待ち続けない）", async () => {
    const stream = streamAi(async () => {
      throw new Error("boom");
    });
    await expect(readAiStream(stream, () => {})).rejects.toThrow("AI の処理でエラーが起きました");
  });

  it("読む側が取り消しても、処理は最後まで進む（利用記録を書くため）", async () => {
    let finished = false;
    const stream = streamAi(async (send) => {
      await new Promise((r) => setTimeout(r, 10));
      send({ type: "text", text: "後から" });
      finished = true;
      return 1;
    });
    await stream.cancel();
    await new Promise((r) => setTimeout(r, 30));
    expect(finished).toBe(true);
  });
});
