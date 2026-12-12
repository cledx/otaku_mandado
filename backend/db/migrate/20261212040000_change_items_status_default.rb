# frozen_string_literal: true

# New items start as "available"; the old "reserved" default contradicted the app.
class ChangeItemsStatusDefault < ActiveRecord::Migration[8.1]
  def change
    change_column_default :items, :status, from: "reserved", to: "available"
  end
end
