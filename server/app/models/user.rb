class User < ApplicationRecord
  AVATAR_CONTENT_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  SignUp = Struct.new(:email, :new_web_user, keyword_init: true)

  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable, :lockable, :confirmable
  validates :first_name, :last_name, presence: true, if: Proc.new { |user| user.pods_access? }
  validates_acceptance_of :terms, if: Proc.new { |user| user.pods_access? }
  validate :avatar_is_a_small_image, if: -> { avatar.attached? && avatar.attachment.new_record? }

  has_one_attached :avatar
  has_many_attached :downloads

  has_many :clients
  has_many :locations
  has_many :measurements
  has_many :users_accounts
  has_many :accounts, through: :users_accounts
  has_and_belongs_to_many :feature_flags
  has_many :notification_settings
  has_many :mobile_user_devices

  after_save :check_pending_downloads
  before_update :generate_confirmation_token, if: -> { will_save_change_to_confirmed_at?(to: nil) }
  after_commit :send_confirmation_instructions, on: :update, if: -> { saved_change_to_confirmed_at?(to: nil) }

  def self.sign_up!(attributes, email_confirmed: false)
    user = new(attributes.merge(pods_access: true))
    owner = user.validate_and_find_email_owner
    raise ActiveRecord::RecordInvalid, user if user.errors.any?

    if owner&.pods_access?
      owner.update_column(:encrypted_password, "") unless owner.confirmed?
      owner.send_sign_up_instructions
      return SignUp.new(email: user.email, new_web_user: nil)
    end

    if owner
      owner.assign_attributes(attributes.except(:password))
      owner.password = attributes[:password] if email_confirmed
      owner.pods_access = true
      user = owner
    end
    if email_confirmed
      user.skip_confirmation!
    else
      user.confirmed_at = nil
    end
    user.save!
    SignUp.new(email: user.email, new_web_user: user)
  end

  def send_sign_up_instructions
    confirmed? ? send_devise_notification(:account_exists) : send_confirmation_instructions
  end

  def validate_and_find_email_owner
    validate
    email_owner = User.find_by(email: email) if errors.of_kind?(:email, :taken)
    errors.delete(:email, :taken)
    email_owner
  end

  def start_setting_password!
    set_reset_password_token if encrypted_password.blank?
  end

  def update_with_password(params)
    current_password = params.delete(:current_password)
    if params[:password].blank?
      params.delete(:password)
      params.delete(:password_confirmation) if params[:password_confirmation].blank?
    end

    if current_password.present? && valid_for_authentication? { valid_password?(current_password) }
      reset_failed_attempts!
      update_and_tell_the_owner_of_a_taken_email(params)
    else
      assign_attributes(params)
      valid?
      errors.add(:current_password, current_password.blank? ? :blank : :invalid)
      false
    end
  ensure
    clean_up_passwords
  end

  def password_required?
    self.pods_access? ? super : false
  end

  def prefers_gb_unit
    self.data_cap_unit == "GB"
  end

  def prefers_tb_unit
    self.data_cap_unit == "TB"
  end

  def member_accounts
    accounts.not_deleted.merge(UsersAccount.not_deleted)
  end

  def shared_accounts
    Account
      .not_deleted
      .joins("JOIN shared_accounts ON shared_accounts.original_account_id = accounts.id")
      .where(
        shared_accounts: {shared_to_account_id: member_accounts}
      )
      .where.not(id: member_accounts)
  end

  def has_pending_downloads
    self.pending_downloads.present? && self.pending_downloads.size > 0
  end

  def has_all_data_pending_download
    return false unless self.has_pending_downloads
    has_pending_download_key 'all-data'
  end

  def has_ndt7_pending_download
    return false unless self.has_pending_downloads
    has_pending_download_key 'ndt7'
  end

  def has_all_measurements_pending_download
    return false unless self.has_pending_downloads
    has_pending_download_key 'all-measurements'
  end

  def has_measurements_pending_download
    return false unless self.has_pending_downloads
    has_pending_download_key 'measurements'
  end

  def get_letter_for_icon
    if self.first_name == '' && self.last_name == '' && self.email == ''
      return "-"
    end
    if self.first_name != ''
      self.first_name[0].upcase
    elsif self.last_name != ''
      self.last_name[0].upcase
    else
      self.email[0].upcase
    end
  end

  def mobile_account_settings
    settings = MobileAccountSettings.find_by(user: self)
    if settings.nil?
      settings = MobileAccountSettings.create!(user: self)
    end
    settings
  end

  protected

  # Port of devise 5.0.3's reconfirmation fix; remove when devise is upgraded.
  def postpone_email_change_until_confirmation_and_regenerate_confirmation_token
    unconfirmed_email_will_change!
    super
  end

  private

  def update_and_tell_the_owner_of_a_taken_email(attributes)
    assign_attributes(attributes)
    email_owner = validate_and_find_email_owner
    return false if errors.any?

    skip_confirmation_notification! if email_owner
    save!(validate: false)
    email_owner&.send_devise_notification(:email_change_attempt)
    true
  end

  def avatar_is_a_small_image
    errors.add(:avatar, "must be a PNG, JPEG, GIF or WebP image") unless AVATAR_CONTENT_TYPES.include?(avatar.content_type)
    errors.add(:avatar, "must be 5 MB or smaller") if avatar.byte_size > 5.megabytes
  end

  def has_pending_download_key(key)
    self.pending_downloads.filter { |p| p.include? key }.size > 0
  end

  def check_pending_downloads
    if saved_change_to_pending_downloads
      ExportsChannel.broadcast_to(self, {has_pending_downloads: self.has_pending_downloads})
    end
  end
end
