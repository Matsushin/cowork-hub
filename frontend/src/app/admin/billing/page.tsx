import Link from "next/link";
import { aiCostYen, billingStatusLabel } from "@/components/admin/billing";
import { Badge } from "@/components/ui/badge";
import { Card } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { formatDateTime, formatMonth } from "@/lib/format";
import { apiFetch } from "@/lib/server/api";
import type { BillingRun } from "@/lib/types";

// 月次の請求の締め（毎月1日・2日に自動で動く）の一覧。月を選ぶと、請求書の訂正や締めの再実行ができる
export default async function AdminBillingPage() {
  const runs = await apiFetch<BillingRun[]>("/admin/billing_runs");

  return (
    <div className="space-y-4">
      <p className="text-sm text-muted-foreground">
        毎月1日・2日に、前の月の請求を確定して会員にお知らせします。止まっている月は、月を開いて「締めを進める」で進められます。
      </p>
      {runs.length === 0 ? (
        <p className="text-sm text-muted-foreground">まだ締めた月はありません。</p>
      ) : (
        <Card className="overflow-x-auto p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead className="px-4">月</TableHead>
                <TableHead className="px-4">状態</TableHead>
                <TableHead className="px-4 text-right">請求書</TableHead>
                <TableHead className="px-4 text-right">お知らせ</TableHead>
                <TableHead className="px-4 text-right">AI のまとめ</TableHead>
                <TableHead className="px-4">完了</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {runs.map((r) => (
                <TableRow key={r.month}>
                  <TableCell className="px-4">
                    <Link href={`/admin/billing/${r.month}`} className="font-medium text-primary underline">
                      {formatMonth(r.month)}
                    </Link>
                  </TableCell>
                  <TableCell className="px-4">
                    <Badge variant={r.status === "completed" ? "secondary" : "default"}>{billingStatusLabel[r.status]}</Badge>
                    {r.last_error && (
                      <Badge variant="destructive" className="ml-1">
                        エラーあり
                      </Badge>
                    )}
                  </TableCell>
                  <TableCell className="px-4 text-right">{r.invoices_count}枚</TableCell>
                  <TableCell className="px-4 text-right">{r.notified_count}通</TableCell>
                  <TableCell className="px-4 text-right">
                    {r.summaries_generated}件（{aiCostYen(r.cost_micro_usd)}）
                  </TableCell>
                  <TableCell className="px-4">{r.completed_at ? formatDateTime(r.completed_at) : "—"}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </Card>
      )}
    </div>
  );
}
