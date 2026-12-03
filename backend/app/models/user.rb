class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :reservations, dependent: :destroy
  has_many :invoices, dependent: :destroy
  has_many :visits, dependent: :destroy
  has_many :ai_requests, dependent: :destroy

  enum :role, { member: 0, admin: 1 }, validate: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true
  validates :password, length: { minimum: 8 }, allow_nil: true
  # .invalid（メールの届かないドメイン）は、システムが作るユーザー（SlackBot）だけが使う。
  # 会員登録やメールアドレスの変更で先に取られると、そのユーザーが管理者にされてしまうため（PR #74 のレビュー）
  attr_accessor :allow_reserved_email
  validate :email_domain_not_reserved, if: :will_save_change_to_email_address?, unless: :allow_reserved_email

  scope :search, ->(q) {
    q.present? ? where("name LIKE :q OR email_address LIKE :q", q: "%#{sanitize_sql_like(q)}%") : all
  }

  def current_membership(on = Date.current)
    memberships.active_on(on).order(started_on: :desc).first
  end

  def current_plan(on = Date.current)
    current_membership(on)&.plan
  end

  # プランを切り替える（現在の契約を前日で終了し、新しい契約を開始）
  def change_plan!(plan, on: Date.current)
    transaction do
      memberships.active_on(on).find_each { |m| m.update!(ended_on: on - 1) }
      memberships.create!(plan:, started_on: on)
    end
  end

  private

  def email_domain_not_reserved
    errors.add(:email_address, :invalid) if email_address.to_s.end_with?(".invalid")
  end
end
