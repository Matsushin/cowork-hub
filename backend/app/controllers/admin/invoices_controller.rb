module Admin
  # 請求書の訂正：今の利用・料金で計算し直した新しい版を出し、古い版は取り消しとして残す（Invoice#reissue!）
  class InvoicesController < BaseController
    def reissue
      invoice = Invoice.find(params[:id])
      successor = invoice.reissue!(reason: params.expect(invoice: [ :reason ])[:reason].to_s.strip)
      render json: AdminInvoiceSerializer.call(successor.reload)
    rescue ArgumentError, Invoice::NoChange => e
      render json: { error: e.message }, status: :unprocessable_content
    end
  end
end
