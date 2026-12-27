require "test_helper"

class TicketRequestsControllerTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    AppSetting.set("direct.venmo_handle", "@Test-Payee")
    AppSetting.set("direct.request_emails", "us@example.com, partner@example.com")
    @game = games(:current_future)
    @second = request("Second Buyer", 1.hour.ago)
    @first = request("First Buyer", 2.hours.ago)
  end

  test "requires login" do
    get ticket_requests_path
    assert_redirected_to login_path
    post approve_ticket_request_path(@first)
    assert_redirected_to login_path
    assert @first.reload.pending?
  end

  test "shows who asked for which game, first come first" do
    sign_in
    get ticket_requests_path

    assert_select "[data-request-game='#{@game.id}'] h2", "vs Denver Nuggets"
    assert_equal [ @first.id, @second.id ], css_select("[data-request]").map { |e| e["data-request"].to_i }
    assert_select "[data-request='#{@first.id}']", text: /1st: First Buyer.*\$495/m
    assert_select "aside a[href=?]", ticket_requests_path, text: "Requests (2)"
  end

  test "approving emails the buyer Mark's Venmo and the total" do
    sign_in
    assert_enqueued_emails(1) { post approve_ticket_request_path(@first) }
    perform_enqueued_jobs

    assert_equal [ "approved", users(:admin) ], [ @first.reload.status, @first.decided_by ]
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ @first.email ], %w[us@example.com partner@example.com] ], [ mail.to, mail.reply_to ]
    assert_equal mail.reply_to, mail.bcc
    [ mail.text_part, mail.html_part ].each do |part|
      body = part.body.to_s
      assert_match "@Test-Payee", body
      assert_match "$495", body
      assert_match %r{https://venmo\.com/Test-Payee\?amount=495&(amp;)?note=Thunder\+vs\+Denver\+Nuggets}, body
    end
  end

  test "only one buyer can be approved for a game" do
    sign_in
    post approve_ticket_request_path(@first)
    assert_no_enqueued_emails { post approve_ticket_request_path(@second) }
    assert_match "already approved for that game", flash[:alert]
    assert_no_enqueued_emails { post approve_ticket_request_path(@first) }

    get ticket_requests_path
    assert_select "form[action=?]", approve_ticket_request_path(@second), count: 0

    post decline_ticket_request_path(@first)
    assert_enqueued_emails(1) { post approve_ticket_request_path(@second) }
  end

  test "nobody is approved without a Venmo username, or for sold seats" do
    sign_in
    [ "", "https://evil.example/x" ].each do |handle|
      AppSetting.set("direct.venmo_handle", handle)
      assert_no_enqueued_emails { post approve_ticket_request_path(@first) }
      get ticket_requests_path
      assert_select "[data-venmo-missing]"
      assert_select "form[action=?]", approve_ticket_request_path(@first), count: 0
    end

    AppSetting.set("direct.venmo_handle", "Test-Payee")
    @game.tickets.create!(seat_number: 1, sale_price: 150)
    assert_no_enqueued_emails { post approve_ticket_request_path(@first) }
    assert_match "sold", flash[:alert]
    assert @first.reload.pending?
  end

  test "passing on a request emails nobody" do
    sign_in
    assert_no_enqueued_emails { post decline_ticket_request_path(@first) }
    get ticket_requests_path
    assert_equal [ @second.id ], css_select("[data-request]").map { |e| e["data-request"].to_i }
    assert_select "details", /First Buyer.*passed/m
  end

  private

  def request(name, at)
    @game.ticket_requests.create!(name: name, email: "#{name.split.first.downcase}@example.com", phone: "405 555 0100",
                                  seats: 3, price_per_ticket: 165, created_at: at)
  end
end
