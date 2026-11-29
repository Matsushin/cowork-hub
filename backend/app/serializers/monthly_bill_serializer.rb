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
        issued_at: invoice.created_at,
        summary: invoice.summary_generated? ? invoice.summary : nil
      }
    }
  end
end
