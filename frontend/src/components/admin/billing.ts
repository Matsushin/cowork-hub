import type { AdminInvoice, BillingRun } from "@/lib/types";

/** 締めの状態の表示（docs/batch/README.md） */
export const billingStatusLabel: Record<BillingRun["status"], string> = {
  issuing: "請求書を作成中",
  summarizing: "AI のまとめを待っています",
  notifying: "お知らせを送信中",
  completed: "完了",
};

export const summaryStatusLabel: Record<AdminInvoice["summary_status"], string> = {
  pending: "未作成",
  generated: "あり",
  rejected: "使わなかった",
  failed: "作れなかった",
  skipped: "なし",
};

/** AI の料金（米ドル×100万）を円の目安にする（1ドル＝155円） */
export const aiCostYen = (microUsd: number) => `約${((microUsd / 1e6) * 155).toFixed(1)}円`;
