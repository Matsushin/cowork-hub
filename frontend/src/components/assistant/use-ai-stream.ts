"use client";

import { useState } from "react";
import { readAiStream, type AiStreamChunk } from "@/lib/ai/progress";

/**
 * AI の Server Action（途中の知らせを送るストリームを返すもの）を呼び、
 * 進み具合（step）と答えの下書き（draft。FAQ だけ）を画面に出すための状態を持つ
 */
export function useAiStream<R>() {
  const [pending, setPending] = useState(false);
  const [step, setStep] = useState<string | null>(null);
  const [draft, setDraft] = useState("");

  /** 最後の結果を返す。通信が切れたなどで結果が届かなければ null */
  const run = async (start: () => Promise<ReadableStream<AiStreamChunk<R>>>): Promise<R | null> => {
    setPending(true);
    setStep(null);
    setDraft("");
    try {
      return await readAiStream(await start(), (chunk) => {
        if (chunk.type === "step") setStep(chunk.label);
        else if (chunk.type === "reset") {
          setDraft("");
          // 道具を使い終えて次の呼び出しに入った。道具の文が残ったままだと、まだ検索しているように見える
          setStep((s) => (s === null ? s : "答えをまとめています"));
        } else setDraft((d) => d + chunk.text);
      });
    } catch (e) {
      console.error("AI の応答を受け取れませんでした", e);
      return null;
    } finally {
      setPending(false);
      setStep(null);
      setDraft("");
    }
  };

  return { pending, step, draft, run };
}
