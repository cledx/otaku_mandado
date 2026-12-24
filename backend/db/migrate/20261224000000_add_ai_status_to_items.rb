# frozen_string_literal: true

# Tracks the background photo analysis for items created from uploads:
# "pending" while ItemMetadataJob runs, then "done" or "failed" (with ai_error).
# NULL for items that were never sent for analysis.
class AddAiStatusToItems < ActiveRecord::Migration[8.1]
  def change
    add_column :items, :ai_status, :string
    add_column :items, :ai_error, :string
  end
end
