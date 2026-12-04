import { AutoCheckoutBadge } from "@/components/AutoCheckoutBadge";
import { MonthNav } from "@/components/MonthNav";
import { Card } from "@/components/ui/card";
import { currentMonthInTokyo, formatDateTime, formatDuration, formatMonth, formatTime, yen } from "@/lib/format";
import { apiFetch } from "@/lib/server/api";
import { requireUser } from "@/lib/server/session";
import type { Bill } from "@/lib/types";
import { loadMonthParams } from "@/lib/search-params";
import type { SearchParams } from "nuqs/server";

export default async function BillingPage({ searchParams }: { searchParams: Promise<SearchParams> }) {
  await requireUser();
  const thisMonth = currentMonthInTokyo();
  const { month: requested } = await loadMonthParams(searchParams);
  const month = requested && requested <= thisMonth ? requested : thisMonth;
  const bill = await apiFetch<Bill>(`/billing?month=${month}`);

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-2xl font-bold">請求</h1>
        <MonthNav month={month} basePath="/billing" max={thisMonth} />
      </div>

      <Card className="gap-1 px-5">
        <p className="text-sm text-muted-foreground">
          {formatMonth(month)}のご請求
          {bill.invoice
            ? `（${formatDateTime(bill.invoice.issued_at)}に${bill.invoice.version > 1 ? "訂正" : "確定"}）`
            : month === thisMonth && "（今日までの利用分）"}
        </p>
        {/* 月次の締めで確定した月は、確定した金額を出す（確定した後に利用や料金が変わっても変えない） */}
        <p className="text-3xl font-bold">{yen(bill.invoice?.total ?? bill.total)}</p>
        {bill.invoice?.reissue_reason && (
          <p className="mt-1 text-xs text-muted-foreground">訂正の理由：{bill.invoice.reissue_reason}</p>
        )}
        {bill.invoice?.summary && <p className="mt-2 text-sm">{bill.invoice.summary}</p>}
        {/* 内訳も、確定した月は請求書の値を出す（合計と内訳の足し算が合うように） */}
        <dl className="mt-3 grid grid-cols-[1fr_auto] gap-y-1 text-sm">
          <dt className="text-muted-foreground">
            月額プラン（{(bill.invoice ? bill.invoice.plan_name : bill.plan?.name) ?? "なし"}）
          </dt>
          <dd className="text-right">{yen(bill.invoice?.plan_fee ?? bill.plan_fee)}</dd>
          <dt className="text-muted-foreground">ドロップイン利用（{bill.invoice?.visit_count ?? bill.visits.length}回）</dt>
          <dd className="text-right">{yen(bill.invoice?.visits_total ?? bill.visits_total)}</dd>
          <dt className="text-muted-foreground">予約（{bill.invoice?.reservation_count ?? bill.reservations.length}件）</dt>
          <dd className="text-right">{yen(bill.invoice?.reservations_total ?? bill.reservations_total)}</dd>
        </dl>
        {bill.invoice && (
          <p className="mt-2 text-xs text-muted-foreground">
            下の明細は今の記録です。確定した後に変わった分は、確定した金額には含みません。
          </p>
        )}
      </Card>

      <div className="grid gap-6 md:grid-cols-2">
        <Card className="px-5">
          <h2 className="font-semibold">ドロップイン利用</h2>
          {bill.visits.length === 0 && <p className="text-sm text-muted-foreground">利用はありません。</p>}
          <ul className="divide-y divide-border text-sm">
            {bill.visits.map((v) => (
              <li key={v.id} className="flex justify-between gap-2 py-2">
                <span>
                  {formatDateTime(v.checked_in_at)}〜{formatTime(v.checked_out_at!)}　{v.location.name}
                  <span className="text-muted-foreground">（{formatDuration(v.duration_minutes)}）</span>{" "}
                  <AutoCheckoutBadge show={v.auto_checked_out} />
                </span>
                <span>{yen(v.amount ?? 0)}</span>
              </li>
            ))}
          </ul>
        </Card>
        <Card className="px-5">
          <h2 className="font-semibold">予約</h2>
          {bill.reservations.length === 0 && <p className="text-sm text-muted-foreground">予約はありません。</p>}
          <ul className="divide-y divide-border text-sm">
            {bill.reservations.map((r) => (
              <li key={r.id} className="flex justify-between gap-2 py-2">
                <span>
                  {formatDateTime(r.starts_at)}〜{formatTime(r.ends_at)}　{r.space.location?.name} {r.space.name}
                </span>
                <span>{yen(r.amount)}</span>
              </li>
            ))}
          </ul>
        </Card>
      </div>
      <p className="text-xs text-muted-foreground">
        月額プラン料金は月末時点（今月は今日時点）のご契約で計算します。月をまたいだ利用はチェックインした月に計上します。
      </p>
    </div>
  );
}
