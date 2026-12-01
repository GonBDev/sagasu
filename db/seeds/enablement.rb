require_relative "enablement_loader"

EnablementLoader.load!

puts "Enablement data: #{ReferenceList.count} lists, #{ReferenceValue.count} values."
