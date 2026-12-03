# 月次の請求の締め（docs/batch/）。請求書（invoices）は締めた時点の値を残し、あとで利用や料金が変わっても変えない
class CreateInvoicesAndBillingRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :invoices do |t|
      t.references :user, null: false, foreign_key: true
      t.date :month, null: false, comment: "対象の月（月初の日付）"
      t.string :plan_name
      t.integer :plan_fee, null: false, default: 0
      t.integer :visit_count, null: false, default: 0
      t.decimal :visit_hours, precision: 6, scale: 1, null: false, default: 0
      t.integer :visits_total, null: false, default: 0
      t.integer :reservation_count, null: false, default: 0
      t.decimal :reservation_hours, precision: 6, scale: 1, null: false, default: 0
      t.integer :reservations_total, null: false, default: 0
      t.integer :total, null: false, default: 0
      t.text :summary, comment: "AI が書いた先月のご利用のまとめ。画面・メールに出すのは summary_status が generated のときだけ"
      t.integer :summary_status, null: false, default: 0
      t.datetime :notified_at
      t.timestamps
    end
    # 同じ会員・同じ月の請求書は1枚だけ（締めを何回流しても二重にならない）
    add_index :invoices, %i[user_id month], unique: true
    add_index :invoices, %i[month summary_status]

    create_table :billing_runs do |t|
      t.date :month, null: false
      t.integer :status, null: false, default: 0
      t.string :ai_batch_id
      t.datetime :ai_batch_submitted_at
      t.integer :invoices_count, null: false, default: 0
      t.integer :summaries_generated, null: false, default: 0
      t.integer :summaries_rejected, null: false, default: 0
      t.integer :summaries_failed, null: false, default: 0
      t.integer :notified_count, null: false, default: 0
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cost_micro_usd, null: false, default: 0
      t.text :last_error
      t.datetime :completed_at
      t.timestamps
    end
    add_index :billing_runs, :month, unique: true
  end
end
