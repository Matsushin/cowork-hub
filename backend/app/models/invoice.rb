# 月次の請求書。締め（MonthlyClose）が作り、作った時点の値を残す（あとで利用や料金が変わっても変えない）
class Invoice < ApplicationRecord
  belongs_to :user

  # AI の「先月のご利用のまとめ」の状態
  #   pending：まだ作っていない／rejected：数字が合わず使わない／failed：作れなかった／skipped：AI を使わない設定
  enum :summary_status, { pending: 0, generated: 1, rejected: 2, failed: 3, skipped: 4 }, prefix: :summary

  scope :for_month, ->(month) { where(month: month.beginning_of_month) }

  # 締めの時点の請求（MonthlyBill）から作る。同じ会員・同じ月はすでにあればそれを返す（何回呼んでも1枚）
  def self.issue!(bill)
    find_by(user: bill.user, month: bill.month) || create!(attributes_from(bill))
  rescue ActiveRecord::RecordNotUnique
    find_by!(user: bill.user, month: bill.month) # 同時に作られたとき
  end

  def self.attributes_from(bill)
    {
      user: bill.user,
      month: bill.month,
      plan_name: bill.plan&.name,
      plan_fee: bill.plan_fee,
      visit_count: bill.visits.size,
      visit_hours: (bill.visits.sum { |v| v.duration_minutes } / 60.0).round(1),
      visits_total: bill.visits_total,
      reservation_count: bill.reservations.size,
      reservation_hours: bill.reservations.sum(&:duration_hours).round(1),
      reservations_total: bill.reservations_total,
      total: bill.total
    }
  end

  # AI に渡す事実（金額・個人の情報は渡さない。まとめの文に金額を書かせないため）
  def summary_facts
    visits = user.visits.finished.where(checked_in_at: month.in_time_zone.all_month).includes(:location)
    reservations = user.reservations.confirmed.where(starts_at: month.in_time_zone.all_month).includes(space: :location)
    {
      month: "#{month.year}年#{month.month}月",
      plan: plan_name,
      drop_in: { count: visit_count, hours: visit_hours.to_f, locations: visits.group_by { |v| v.location.name }.transform_values(&:size) },
      reservations: { count: reservation_count, hours: reservation_hours.to_f,
                      locations: reservations.group_by { |r| r.space.location.name }.transform_values(&:size) }
    }
  end
end
