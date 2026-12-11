require "test_helper"

class SecretsHelperTest < ActiveSupport::TestCase
  teardown { srand(Minitest.seed) }

  def pod_secret_characters
    "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars.sort
  end

  def invite_secret_characters
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".chars.sort
  end

  test "pod secrets do not repeat after the same srand seed" do
    srand(1234)
    first = SecretsHelper.create_human_readable_secret(11)
    srand(1234)
    second = SecretsHelper.create_human_readable_secret(11)

    assert_not_equal first, second
  end

  test "invite secrets do not repeat after the same srand seed" do
    srand(1234)
    first = SecretsHelper.create_secret(16)
    srand(1234)
    second = SecretsHelper.create_secret(16)

    assert_not_equal first, second
  end

  test "a pod secret is 11 characters from letters and 2 to 9 without o, l, I and O" do
    secrets = Array.new(200) { SecretsHelper.create_human_readable_secret(11) }

    assert secrets.all? { |secret| secret.length == 11 }
    assert_equal pod_secret_characters, secrets.join.chars.uniq.sort
  end

  test "an invite secret is 16 characters from letters and digits" do
    secrets = Array.new(200) { SecretsHelper.create_secret(16) }

    assert secrets.all? { |secret| secret.length == 16 }
    assert_equal invite_secret_characters, secrets.join.chars.uniq.sort
  end
end
