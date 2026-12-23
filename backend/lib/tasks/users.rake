# frozen_string_literal: true

namespace :users do
  desc "Flag accounts still using the default admin-provisioned password so they must change it"
  task flag_default_passwords: :environment do
    default = V1::AccountsController::DEFAULT_PASSWORD
    flagged = User.where(must_change_password: false).find_each.select { |u| u.valid_password?(default) }
    User.where(id: flagged.map(&:id)).update_all(must_change_password: true)
    puts "Flagged #{flagged.size} account(s): #{flagged.map(&:email).join(', ')}"
  end
end
