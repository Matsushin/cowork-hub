module BillingRunSerializer
  def self.call(run)
    run.slice(:status, :ai_batch_id, :ai_batch_submitted_at, :invoices_count, :summaries_generated, :summaries_rejected,
              :summaries_failed, :notified_count, :input_tokens, :output_tokens, :cost_micro_usd, :last_error,
              :completed_at, :updated_at).merge(month: run.month.strftime("%Y-%m"))
  end
end
