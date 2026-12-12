# frozen_string_literal: true

# The permanent catalog was identified by name == "Shop", so renaming it broke
# the shop and any sale named "Shop" became a second one. A flag plus a partial
# unique index allows exactly one kept shop.
class AddShopToSales < ActiveRecord::Migration[8.1]
  def up
    add_column :sales, :shop, :boolean, default: false, null: false

    execute <<~SQL
      UPDATE sales SET shop = TRUE
      WHERE id = (SELECT MIN(id) FROM sales WHERE name = 'Shop' AND deleted_at IS NULL)
    SQL

    add_index :sales, :shop, unique: true, where: "shop AND deleted_at IS NULL",
                             name: "index_sales_on_single_kept_shop"
  end

  def down
    remove_index :sales, name: "index_sales_on_single_kept_shop"
    remove_column :sales, :shop
  end
end
