class MakeEmailVerificationCodesLoginOnly < ActiveRecord::Migration[6.1]
  def up
    remove_reference :email_verification_codes, :mobile_user_device, foreign_key: true, index: true
    remove_column :email_verification_codes, :reason
    execute "DELETE FROM email_verification_codes WHERE device_id IS NULL"
    change_column_null :email_verification_codes, :device_id, false
    add_column :email_verification_codes, :attempts, :integer, null: false, default: 0
    add_index :email_verification_codes, [:email, :created_at]
    add_index :email_verification_codes, :device_id
  end

  def down
    remove_index :email_verification_codes, :device_id
    remove_index :email_verification_codes, [:email, :created_at]
    remove_column :email_verification_codes, :attempts
    change_column_null :email_verification_codes, :device_id, true
    add_column :email_verification_codes, :reason, :string
    add_reference :email_verification_codes, :mobile_user_device, foreign_key: true, index: true
  end
end
