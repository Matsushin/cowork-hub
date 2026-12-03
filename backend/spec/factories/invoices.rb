FactoryBot.define do
  factory :invoice do
    user
    month { Date.current.prev_month.beginning_of_month }
  end
end
