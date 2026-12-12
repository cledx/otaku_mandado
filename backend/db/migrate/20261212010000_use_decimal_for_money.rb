# frozen_string_literal: true

# Money was stored as float. Yen and pesos both fit in decimal(12, 2).
class UseDecimalForMoney < ActiveRecord::Migration[8.1]
  def up
    change_column :items, :price, :decimal, precision: 12, scale: 2
    change_column :items, :mx_price, :decimal, precision: 12, scale: 2
    change_column :users, :total_spent, :decimal, precision: 12, scale: 2, default: 0, null: false
  end

  def down
    change_column :items, :price, :float
    change_column :items, :mx_price, :float
    change_column :users, :total_spent, :float, default: 0.0, null: false
  end
end
