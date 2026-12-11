class EmailVerificationCode < ApplicationRecord
  VALID_FOR = 10.minutes
  TRIES_PER_CODE = 5
  CODES_PER_EMAIL_PER_HOUR = 5

  validates :email, presence: true
  validates :device_id, presence: true

  before_validation do
    self.email = email&.strip&.downcase
  end

  before_create do
    self.valid_until = (Time.current + VALID_FOR)
    self.code = SecureRandom.random_number(10**6).to_s.rjust(6, "0")
  end

  def self.issue(attributes)
    code = new(attributes)
    return code if code.invalid?

    transaction do
      connection.execute(sanitize_sql([
        "SELECT pg_advisory_xact_lock(hashtext('email_verification_codes'), hashtext(?))", code.email
      ]))
      if where(email: code.email).where("created_at > ?", 1.hour.ago).count >= CODES_PER_EMAIL_PER_HOUR
        code.errors.add(:email, :too_many_codes, message: "was sent too many codes, try again later")
      else
        code.save!
      end
    end
    code
  end

  def self.latest_for_device(device_id)
    where(device_id: device_id).order(:id).last
  end

  def spend_try(given_code)
    return :expired if expired?

    try_taken = self.class.where(id: id).where("attempts < ?", TRIES_PER_CODE).update_all("attempts = attempts + 1") == 1
    return :too_many_attempts unless try_taken

    Rack::Utils.secure_compare(code, given_code.to_s) ? :accepted : :invalid
  end

  def expired?
    valid_until <= Time.current
  end

  def expire!
    self.update!(valid_until: Time.current)
  end
end
