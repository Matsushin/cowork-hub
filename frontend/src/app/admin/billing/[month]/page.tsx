import Link from "next/link";
import { notFound } from "next/navigation";
import { advanceBillingClose } from "@/app/actions/admin";
import { aiCostYen, billingStatusLabel, summaryStatusLabel } from "@/components/admin/billing";
import { ReissueForm } from "@/components/admin/ReissueForm";
import { ActionButton } from "@/components/form";
import { Badge } from "@/components/ui/badge";
import { Card } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { ApiError } from "@/lib/api-error";
import { formatDateTime, formatMonth, isValidMonth, yen } from "@/lib/format";
import { apiFetch } from "@/lib/server/api";
import type { BillingRunDetail } from "@/lib/types";

export default async function AdminBillingMonthPage({ params }: { params: Promise<{ month: string }> }) {
  const { month } = await params;
  if (!isValidMonth(month)) notFound();
  const run = await apiFetch<BillingRunDetail>(`/admin/billing_runs/${month}`).catch((e) => {
    if (e instanceof ApiError && e.status === 404) notFound();
    throw e;
  });
  const differing = run.invoices.filter((i) => i.differs);

  return (
    <div className="space-y-6">
      <Link href="/admin/billing" className="text-sm text-muted-foreground underline">
        ← 請求の締めの一覧
      </Link>

      <Card className="space-y-3 px-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-xl font-semibold">{formatMonth(month)}の締め</h2>
            <p className="text-sm">
              <Badge variant={run.status === "completed" ? "secondary" : "default"}>{billingStatusLabel[run.status]}</Badge>
              {run.completed_at && <span className="ml-2 text-muted-foreground">{formatDateTime(run.completed_at)}に完了</span>}
            </p>
          </div>
          {run.status !== "completed" && (
            <ActionButton
              action={advanceBillingClose.bind(null, month)}
              confirm={{
                title: "締めを1回進めますか？",
                description: "止まっているところから続きを進めます。何回押しても、請求書やお知らせが二重になることはありません。",
                actionLabel: "進める",
              }}
            >
              締めを進める
            </ActionButton>
          )}
        </div>
        <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-sm sm:grid-cols-4">
          <dt className="text-muted-foreground">請求書</dt>
          <dd>{run.invoices_count}枚</dd>
          <dt className="text-muted-foreground">お知らせ</dt>
          <dd>{run.notified_count}通</dd>
          <dt className="text-muted-foreground">AI のまとめ</dt>
          <dd>
            {run.summaries_generated}件（使わなかった {run.summaries_rejected}・作れなかった {run.summaries_failed}）
          </dd>
          <dt className="text-muted-foreground">AI の料金</dt>
          <dd>{aiCostYen(run.cost_micro_usd)}</dd>
        </dl>
        {run.last_error && (
          <p role="alert" className="rounded-md bg-destructive/10 p-2 text-sm text-destructive">
            直前のエラー：{run.last_error}
          </p>
        )}
      </Card>

      {differing.length > 0 && (
        <p role="status" className="rounded-md border border-border bg-accent p-3 text-sm">
          確定した後に、利用や料金が変わった請求書が{differing.length}枚あります。内容を確かめて、必要なら訂正してください。
        </p>
      )}

      <Card className="overflow-x-auto p-0">
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="px-4">会員</TableHead>
              <TableHead className="px-4 text-right">確定した合計</TableHead>
              <TableHead className="px-4 text-right">今の値で計算</TableHead>
              <TableHead className="px-4">AI のまとめ</TableHead>
              <TableHead className="px-4">お知らせ</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {run.invoices.map((i) => (
              <TableRow key={i.id} className="align-top">
                <TableCell className="px-4">
                  <Link href={`/admin/users/${i.user.id}`} className="underline">
                    {i.user.name}
                  </Link>
                  {i.version > 1 && (
                    <Badge variant="outline" className="ml-2">
                      第{i.version}版
                    </Badge>
                  )}
                  {i.reissue_reason && <p className="text-xs text-muted-foreground">訂正の理由：{i.reissue_reason}</p>}
                  {i.differs && (
                    <div className="mt-2">
                      <ReissueForm invoiceId={i.id} month={month} />
                    </div>
                  )}
                </TableCell>
                <TableCell className="px-4 text-right font-medium">{yen(i.total)}</TableCell>
                <TableCell className="px-4 text-right">
                  {i.current_total === null ? "—" : yen(i.current_total)}
                  {i.differs && (
                    <Badge variant="destructive" className="ml-2">
                      差額あり
                    </Badge>
                  )}
                </TableCell>
                <TableCell className="px-4 text-sm">
                  {summaryStatusLabel[i.summary_status]}
                  {i.summary && i.summary_status !== "generated" && (
                    <p className="max-w-xs text-xs text-muted-foreground">（使わなかった文）{i.summary}</p>
                  )}
                </TableCell>
                <TableCell className="px-4 text-sm">{i.notified_at ? formatDateTime(i.notified_at) : "未送信"}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </Card>

      {run.voided_invoices.length > 0 && (
        <Card className="space-y-2 px-5">
          <h3 className="font-semibold">訂正で取り消した版</h3>
          <ul className="divide-y divide-border text-sm">
            {run.voided_invoices.map((i) => (
              <li key={i.id} className="flex flex-wrap justify-between gap-2 py-2">
                <span>
                  {i.user.name}　第{i.version}版　{yen(i.total)}
                </span>
                <span className="text-muted-foreground">
                  {i.voided_at && formatDateTime(i.voided_at)}に取り消し（{i.void_reason}）
                </span>
              </li>
            ))}
          </ul>
        </Card>
      )}
    </div>
  );
}
