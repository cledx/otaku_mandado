# frozen_string_literal: true

# Accounts provisioned by an admin start with a shared default password; this
# flag forces the user to pick their own before using the rest of the API.
class AddMustChangePasswordToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :must_change_password, :boolean, default: false, null: false
  end
end
