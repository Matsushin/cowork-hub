module Admin
  # 月次の請求の締め（docs/batch/README.md）の状態を見て、手で進める
  class BillingRunsController < BaseController
    include MonthParam

    def index
      render json: BillingRun.order(month: :desc).limit(24).map { |r| BillingRunSerializer.call(r) }
    end

    # その月の締めと、有効な請求書（今の値との差つき）と、取り消した版
    def show
      month = month_param
      run = BillingRun.find_by!(month:)
      invoices = Invoice.where(month:).includes(:user).order(:user_id, :version)
      # 締め忘れの利用は、会員ごとではなく1回だけまとめて締めてから、今の値を計算する
      Visit.auto_check_out_overdue!
      render json: BillingRunSerializer.call(run).merge(
        invoices: invoices.reject(&:voided?).map { |i| AdminInvoiceSerializer.call(i, current: i.current_attributes(auto_check_out: false)) },
        voided_invoices: invoices.select(&:voided?).map { |i| AdminInvoiceSerializer.call(i) }
      )
    end

    # 締めを1回進める（非同期）。定期実行を逃した月や、止まった月を手で進めるため
    def advance
      month = month_param
      if month >= Date.current.beginning_of_month
        return render json: { error: "締められるのは先月以前の月だけです" }, status: :unprocessable_content
      end

      BillingCloseJob.perform_later(month.iso8601)
      render json: { month: month.strftime("%Y-%m"), message: "締めを進める処理を受け付けました" }, status: :accepted
    end

    private

    # URL の :id は「2026-11」の形の月
    def month_param
      params[:month] = params[:id] if params[:id]
      super
    end
  end
end
