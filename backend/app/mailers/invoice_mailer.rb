# 月次の請求が確定したことを会員に知らせる（締め MonthlyClose から deliver_later で呼ぶ）
class InvoiceMailer < ApplicationMailer
  include ReservationMailerHelper # yen
  helper ReservationMailerHelper

  # 請求書を訂正したとき（Invoice#reissue!）
  def reissued
    @invoice = params[:invoice]
    @previous = params[:previous]
    mail to: @invoice.user.email_address,
         subject: "【ee-office】#{@invoice.month.month}月のご利用料金を訂正しました（#{yen(@invoice.total)}）"
  end

  def issued
    @invoice = params[:invoice]
    mail to: @invoice.user.email_address,
         subject: "【ee-office】#{@invoice.month.month}月のご利用料金が確定しました（#{yen(@invoice.total)}）"
  end
end
