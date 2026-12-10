require "test_helper"

class GetStartedFormTest < ActionDispatch::IntegrationTest
  setup do
    @other_draft = PublicPageContactSubmission.create!(
      first_name: "Other", last_name: "Visitor", email: "other@example.com",
      phone_number: "555-0100", state: "Texas", county: "Crosby",
      consumer_type: :residential, isp: "Other ISP"
    )
  end

  test "the form does not show a draft from another visit" do
    get get_started_modal_path(submission_id: @other_draft.id)

    assert_response :success
    assert_equal "", css_select("#email").first["value"]
  end

  test "step 1 does not change a draft from another visit" do
    post get_started_modal_step_1_submit_path,
         params: { submission: step_1_params.merge(id: @other_draft.id, first_name: "Changed") },
         headers: turbo_stream

    assert_response :success
    assert_equal "Other", @other_draft.reload.first_name
  end

  test "step 2 does not change a draft from another visit" do
    post get_started_modal_step_1_submit_path, params: { submission: step_1_params }, headers: turbo_stream

    post get_started_modal_step_2_submit_path,
         params: { submission: { id: @other_draft.id, isp: "Changed ISP" } },
         headers: turbo_stream

    assert_response :success
    assert_equal "Other ISP", @other_draft.reload.isp
  end

  test "a visitor fills both steps, goes back to step 1, and sends one submission" do
    get get_started_modal_path
    assert_equal "", css_select("#email").first["value"]

    assert_difference -> { PublicPageContactSubmission.count }, 1 do
      post get_started_modal_step_1_submit_path, params: { submission: step_1_params }, headers: turbo_stream
    end
    assert_select "#isp"
    assert_select "a[href=?]", get_started_modal_path
    submission = PublicPageContactSubmission.find_by!(email: "jane@example.com")

    get get_started_modal_path
    assert_equal "jane@example.com", css_select("#email").first["value"]

    assert_no_difference -> { PublicPageContactSubmission.count } do
      post get_started_modal_step_1_submit_path,
           params: { submission: step_1_params.merge(first_name: "Janet") },
           headers: turbo_stream
    end

    assert_enqueued_email_with PublicSubmissionMailer, :new_submission, args: { submission: submission } do
      post get_started_modal_step_2_submit_path, params: { submission: { isp: "Jane ISP" } }, headers: turbo_stream
    end
    assert_includes response.body, "We've received your details"
    submission.reload
    assert_equal ["Janet", "Jane ISP", true], [submission.first_name, submission.isp, submission.step_2_completed]

    get get_started_modal_path
    assert_equal "", css_select("#email").first["value"]
  end

  test "step 2 answers not found when the visit has no draft" do
    post get_started_modal_step_2_submit_path,
         params: { submission: { id: @other_draft.id, isp: "Changed ISP" } },
         headers: turbo_stream

    assert_response :not_found
    assert_equal "Other ISP", @other_draft.reload.isp
  end

  private

  def step_1_params
    {
      first_name: "Jane", last_name: "Doe", email: "jane@example.com", phone_number: "555-0199",
      consumer_type: "0", business_name: "", state: "michigan", county: "Gladwin",
      other_state: "", other_county: ""
    }
  end

  def turbo_stream
    { "Accept" => "text/vnd.turbo-stream.html" }
  end
end
