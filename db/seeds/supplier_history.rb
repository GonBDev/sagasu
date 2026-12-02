require Rails.root.join("db/seeds/supplier_history_loader")

seed_demo_data = Rails.env.development? ||
                 (Rails.env.production? && ENV["SAGASU_SEED_DEMO"] == "1")
abort "Synthetic supplier history seeds require development or SAGASU_SEED_DEMO=1 in production." unless seed_demo_data

result = SupplierHistoryLoader.load!
purchase_result = result.fetch(:purchase_histories)
homologation_result = result.fetch(:homologations)

puts "Supplier history import complete."
puts "Purchase positions: #{purchase_result.fetch(:rows)} total, " \
     "#{purchase_result.fetch(:created)} created, #{purchase_result.fetch(:unchanged)} unchanged."
puts "Homologations: #{homologation_result.fetch(:rows)} total, " \
     "#{homologation_result.fetch(:created)} created, #{homologation_result.fetch(:unchanged)} unchanged."
