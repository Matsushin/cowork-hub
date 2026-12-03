namespace :billing do
  desc "月次の請求の締めを進める（既定は前の月。例：bin/rails 'billing:close[2026-11]'）。何回流しても二重にならない"
  task :close, [ :month ] => :environment do |_task, args|
    month = args[:month].present? ? Date.strptime(args[:month], "%Y-%m") : MonthlyClose.default_month
    outcome = MonthlyClose.tick!(month:)
    puts outcome.message
  end
end
