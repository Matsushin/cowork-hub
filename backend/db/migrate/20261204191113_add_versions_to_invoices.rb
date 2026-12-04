# 請求書の訂正（docs/batch/README.md）。確定した請求書は書き換えず、新しい版を出して古い版は取り消し（voided）として残す
class AddVersionsToInvoices < ActiveRecord::Migration[8.1]
  def change
    add_column :invoices, :version, :integer, null: false, default: 1, comment: "版（訂正するたびに1つ増える）"
    add_column :invoices, :voided_at, :datetime, comment: "取り消した日時（新しい版に置き換えた）"
    add_column :invoices, :void_reason, :string, comment: "取り消した理由"
    add_column :invoices, :reissue_reason, :string, comment: "この版を出した理由（訂正のとき）"
    # 有効な（取り消していない）版なら1、取り消したら NULL。MySQL の一意の制約は NULL を重複とみなさないので、
    # (user_id, month, active_flag) の一意で「会員・月ごとに有効な請求書は1枚だけ」を DB で守る
    add_column :invoices, :active_flag, :virtual, type: :integer, as: "(IF(voided_at IS NULL, 1, NULL))", stored: true

    remove_index :invoices, %i[user_id month], unique: true
    add_index :invoices, %i[user_id month active_flag], unique: true, name: "index_invoices_on_user_month_active"
    add_index :invoices, %i[user_id month version], unique: true
  end
end
