// AI の応答を少しずつ画面に送るための形（サーバーと画面の両方で使う。docs/ai/README.md「応答を少しずつ表示する」）
//
// - step：AI が道具を使い始めた（「拠点を検索しています」など、進み具合を出す）
// - reset：AI への次の呼び出しが始まった（下書きの文を消す。道具を使う前に書いた前置きを残さないため）
// - text：答えの文の続き（FAQ だけ。予約・分析は答えを API の値と照らし合わせてから出すので、文は流さない）
// - result：最後の結果。今までの Server Action の戻り値と同じ形（照らし合わせ済み）

export type AiStreamChunk<R> =
  { type: "step"; label: string } | { type: "reset" } | { type: "text"; text: string } | { type: "result"; result: R };

/** runAiFeature が Claude の応答を読みながら知らせること */
export type AiProgressEvent = { type: "turn" } | { type: "tool"; name: string } | { type: "text"; text: string };

const TOOL_LABELS: Record<string, string> = {
  search_locations: "拠点を検索しています",
  get_location: "拠点の詳細を確かめています",
  get_availability: "空き状況を確かめています",
  list_plans: "料金プランを確かめています",
  get_usage_stats: "利用状況を集計しています",
  get_member_stats: "会員数を集計しています",
  get_sales: "売上を集計しています",
  search_rules: "ご利用ルールを検索しています",
};

/** 道具の名前を、画面に出す文にする（知らない道具は名前を出さない） */
export function toolLabel(name: string): string {
  return TOOL_LABELS[name] ?? "調べています";
}

/** AiProgressEvent を画面に送る形にする。text は流してよい機能のときだけ送る */
export function toChunk<R>(event: AiProgressEvent, { streamText }: { streamText: boolean }): AiStreamChunk<R> | null {
  if (event.type === "turn") return { type: "reset" };
  if (event.type === "tool") return { type: "step", label: toolLabel(event.name) };
  return streamText ? { type: "text", text: event.text } : null;
}

/**
 * Server Action の中で、AI の処理を動かしながら途中の知らせを送るストリームを作る。
 * run は最後の結果を返す（例外は投げずに、エラーも結果の形で返す）
 */
export function streamAi<R>(run: (send: (chunk: AiStreamChunk<R>) => void) => Promise<R>): ReadableStream<AiStreamChunk<R>> {
  return new ReadableStream<AiStreamChunk<R>>({
    // start が終わるのを待たずに読めるよう、処理は start の外で進める
    start(controller) {
      let open = true;
      const send = (chunk: AiStreamChunk<R>) => {
        if (!open) return;
        try {
          controller.enqueue(chunk);
        } catch {
          // 画面を閉じた後などで送れなくても、AI の処理と利用記録は最後まで行う
          open = false;
        }
      };
      void (async () => {
        try {
          const result = await run(send);
          send({ type: "result", result });
          if (open) controller.close();
        } catch (e) {
          // run はエラーも結果の形で返すはず。想定外の例外でも、画面が待ち続けないようにストリームを終える
          console.error("AI の処理で想定外のエラー", e);
          if (open) controller.error(new Error("AI の処理でエラーが起きました"));
        }
      })();
    },
  });
}

/** 画面側：ストリームを読み、知らせごとに onChunk を呼ぶ。最後の結果を返す（届かなければ null） */
export async function readAiStream<R>(
  stream: ReadableStream<AiStreamChunk<R>>,
  onChunk: (chunk: Exclude<AiStreamChunk<R>, { type: "result" }>) => void,
): Promise<R | null> {
  const reader = stream.getReader();
  let result: R | null = null;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return result;
    if (value.type === "result") result = value.result;
    else onChunk(value);
  }
}
