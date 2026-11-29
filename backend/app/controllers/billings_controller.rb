class BillingsController < ApplicationController
  include MonthParam

  def show
    Visit.auto_check_out_overdue!(policy_scope(Visit))
    month = month_param
    invoice = current_user.invoices.find_by(month:) # 月次の締めで確定していれば、その請求書も返す
    render json: MonthlyBillSerializer.call(MonthlyBill.new(user: current_user, month:), invoice:)
  end
end
