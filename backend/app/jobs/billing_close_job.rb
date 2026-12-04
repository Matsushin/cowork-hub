# 管理画面の「締めを進める」から、月次の請求の締めを1回進める（MonthlyClose.tick!）
# 画面の要求の中で動かすと、AI のバッチへの送信などで時間がかかるので、非同期の処理（Solid Queue）にする
class BillingCloseJob < ApplicationJob
  queue_as :default

  def perform(month_iso)
    MonthlyClose.tick!(month: Date.iso8601(month_iso))
  end
end
