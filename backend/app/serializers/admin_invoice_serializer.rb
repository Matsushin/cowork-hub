# 管理画面の請求書。確定した値と、今の利用・料金で計算し直した合計（current_total）を並べ、差があれば訂正できるようにする
module AdminInvoiceSerializer
  def self.call(invoice, current: nil)
    invoice.slice(:id, :version, :plan_name, :plan_fee, :visit_count, :visits_total, :reservation_count,
                  :reservations_total, :total, :summary_status, :notified_at, :reissue_reason, :voided_at, :void_reason)
           .merge(
             issued_at: invoice.created_at,
             summary: invoice.summary,
             user: invoice.user.slice(:id, :name),
             current_total: current && current[:total],
             differs: current ? invoice.differs_from_current?(current) : nil
           )
  end
end
