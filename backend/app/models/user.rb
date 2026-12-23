# frozen_string_literal: true

# Authenticated account (Devise + JWT). Role defaults to client; admin is assigned out of band.
class User < ApplicationRecord
  ROLES = %w[admin client].freeze

  # In-memory default; DB column also defaults to "client" (see AddRoleToUsers migration).
  attribute :role, :string, default: "client"

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  include Devise::JWT::RevocationStrategies::JTIMatcher

  devise :database_authenticatable, :registerable, :validatable,
         :jwt_authenticatable, jwt_revocation_strategy: self

  validates :role, inclusion: { in: ROLES }

  has_many :orders, dependent: :destroy

  # total_spent is a cache of the paid_amount of the user's kept orders. A single
  # UPDATE keeps it correct when several lines of one order change at once.
  def self.recalculate_total_spent!(user_id)
    where(id: user_id).update_all(<<~SQL.squish)
      total_spent = (
        SELECT COALESCE(SUM(orders.paid_amount), 0) FROM orders
        WHERE orders.user_id = users.id AND orders.deleted_at IS NULL
      )
    SQL
  end
end
