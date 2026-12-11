require "test_helper"

class AvatarUploadTest < ActionDispatch::IntegrationTest
  def png
    fixture_file_upload("avatar.png", "image/png")
  end

  def pdf_sent_as_png
    fixture_file_upload("document.pdf", "image/png")
  end

  def png_over_5_mb
    Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1A\n".b + "\0" * 5.megabytes), "image/png", original_filename: "big.png")
  end

  def sign_up_with(avatar)
    post "/users/register", params: { user: { first_name: "New", last_name: "User", email: "new@example.com", password: "password1234", terms: "on", avatar: avatar } }, headers: { "Accept" => "*/*" }
    User.find_by(email: "new@example.com")&.avatar
  end

  def sign_up_from_invite_with(avatar)
    token = invite_token("invited@example.com")
    post "/users/register_from_invite", params: { user: { first_name: "Invited", last_name: "User", email: "invited@example.com", password: "password1234", terms: "on", avatar: avatar }, token: token }, headers: { "Accept" => "*/*" }
    User.find_by(email: "invited@example.com")&.avatar
  end

  def change_avatar_to(avatar)
    sign_in users(:user1)
    patch update_authed_avatar_path, params: { user: { avatar: avatar } }
    users(:user1).reload.avatar
  end

  def change_profile_with(avatar)
    sign_in users(:user1)
    patch update_authed_name_and_avatar_path, params: { user: { first_name: "User1", last_name: "Test", avatar: avatar } }
    users(:user1).reload.avatar
  end

  { "sign up" => :sign_up_with, "invite sign up" => :sign_up_from_invite_with, "the avatar change" => :change_avatar_to, "the profile change" => :change_profile_with }.each do |form, upload|
    test "#{form} keeps a png avatar" do
      avatar = send(upload, png)

      assert avatar.attached?
      assert_equal "image/png", avatar.content_type
    end

    test "#{form} refuses an avatar that is not an image" do
      assert_not send(upload, pdf_sent_as_png)&.attached?
    end

    test "#{form} refuses an avatar over 5 MB" do
      assert_not send(upload, png_over_5_mb)&.attached?
    end
  end

  test "a refused avatar change goes back with the reason" do
    change_avatar_to(pdf_sent_as_png)

    assert_redirected_to edit_user_registration_path
    assert_match(/must be a PNG, JPEG, GIF or WebP image/, flash[:alert])
  end

  test "a refused profile change goes back with the reason" do
    change_profile_with(pdf_sent_as_png)

    assert_redirected_to edit_user_registration_path
    assert_match(/must be a PNG, JPEG, GIF or WebP image/, flash[:alert])
  end

  test "an avatar upload runs no ImageMagick command" do
    commands = StringIO.new
    default_logger = MiniMagick.logger
    MiniMagick.logger = Logger.new(commands, level: :debug)

    perform_enqueued_jobs { change_avatar_to(png) }

    assert_empty commands.string
  ensure
    MiniMagick.logger = default_logger
  end

  test "an avatar upload stores no image dimensions" do
    avatar = perform_enqueued_jobs { change_avatar_to(png) }

    assert_nil avatar.metadata[:width]
    assert_nil avatar.metadata[:height]
  end

  test "the account page shows the uploaded avatar's resized images" do
    change_avatar_to(png)

    get edit_user_registration_path
    sources = css_select("img.avatars--avatar-image").map { |img| img["src"] }.uniq

    assert_not_empty sources
    sources.each do |source|
      get source
      follow_redirect!
      assert_response :ok
      assert response.body.start_with?("\x89PNG".b), "#{source} is not a PNG"
    end
  end

  test "the avatar change with no file removes the avatar" do
    change_avatar_to(png)

    patch update_authed_avatar_path

    assert_not users(:user1).reload.avatar.attached?
  end

  test "an avatar over 5 MB stored before the limit does not stop a name change" do
    user = users(:user1)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("\x89PNG\r\n\x1A\n".b + "\0" * 5.megabytes), filename: "big.png")
    ActiveStorage::Attachment.create!(record: user, name: "avatar", blob: blob)
    sign_in user

    patch update_authed_user_name_path, params: { user: { first_name: "Renamed", last_name: "User" } }

    assert_equal "Renamed", user.reload.first_name
  end
end
