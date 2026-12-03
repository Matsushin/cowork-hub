# 月次の請求の締めの実行の記録（月に1つ）。締め（MonthlyClose）が状態を1段ずつ進める
#   issuing（請求書を作る）→ summarizing（AI のまとめを待つ）→ notifying（お知らせを送る）→ completed
class BillingRun < ApplicationRecord
  enum :status, { issuing: 0, summarizing: 1, notifying: 2, completed: 3 }, validate: true

  validates :month, presence: true, uniqueness: true

  def invoices = Invoice.for_month(month)
end
