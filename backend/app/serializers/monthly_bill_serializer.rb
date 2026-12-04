module MonthlyBillSerializer
  def self.call(bill, invoice: nil)
    {
      month: bill.month.strftime("%Y-%m"),
      plan: bill.plan && PlanSerializer.call(bill.plan),
      plan_fee: bill.plan_fee,
      visits: bill.visits.map { |v| VisitSerializer.call(v) },
      visits_total: bill.visits_total,
      reservations: bill.reservations.map { |r| ReservationSerializer.call(r) },
      reservations_total: bill.reservations_total,
      total: bill.total,
      invoice: invoice && {
        total: invoice.total,
        plan_name: invoice.plan_name,
        plan_fee: invoice.plan_fee,
        visit_count: invoice.visit_count,
        visits_total: invoice.visits_total,
        reservation_count: invoice.reservation_count,
        reservations_total: invoice.reservations_total,
        issued_at: invoice.created_at,
        version: invoice.version,
        reissue_reason: invoice.reissue_reason,
        summary: invoice.summary_generated? ? invoice.summary : nil
      }
    }
  end
end
