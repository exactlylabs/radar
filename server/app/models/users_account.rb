class UsersAccount < ApplicationRecord
  belongs_to :user
  belongs_to :account

  has_secure_token :token

  scope :not_deleted, -> { where({ deleted_at: nil }) }

  def get_badge_style
    "badge-light-success"
  end

  def status_to_human
    "Active"
  end

  def is_shared?
    false
  end

  def is_all_accounts?
    false
  end
end
