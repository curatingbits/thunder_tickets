require "test_helper"

class StorefrontControllerTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    StorefrontController::RATE_STORE.clear
    @game = games(:current_future)
    @listing = list(@game, 182.25)
  end

  test "anyone can see our listed seats, 10% over our list price and under Ticketmaster" do
    get storefront_path

    assert_response :success
    assert_select "[data-offer='#{@game.id}']" do
      assert_select "[data-price]", "$165"
      assert_select "s", "$182"
      assert_select "p", /Save \$17 each/
      assert_select "p", /3 seats together, sold as a set/
    end
    assert_select "a[href=?]", root_path, { count: 0 }, "nothing from the signed-in app"
  end

  test "the markup comes from Settings, and a price that beats nothing claims no savings" do
    AppSetting.set("direct.markup_pct", 0)
    get storefront_path
    assert_select "[data-price]", "$150"

    AppSetting.set("direct.markup_pct", 30)
    get storefront_path
    assert_select "[data-price]", "$195"
    assert_select "s", count: 0
  end

  test "only seats that are listed and unsold show" do
    @game.tickets.create!(seat_number: 2, sale_price: 150)
    get storefront_path
    assert_select "[data-offer]", text: /2 seats sold as a set/

    @listing.update!(status: "ended", end_reason: "delisted", ended_at: Time.current)
    @game.listings.create!(kind: "hold", seat_numbers: [ 1 ])
    get storefront_path
    assert_select "[data-offer]", count: 0
    assert_match "Nothing for sale right now", response.body
  end

  test "a game leaves the page at tip-off" do
    @game.update!(game_date: Date.current, tipoff_at: 1.minute.ago)
    get storefront_path
    assert_select "[data-offer]", count: 0
  end

  test "the seats sell only as a set" do
    get storefront_game_path(@game)
    assert_select "[data-total]", /3 tickets at \$165 each:\s+\$495 total/
    assert_select "[name='ticket_request[quantity]']", count: 0
  end

  test "requests go to the people in Settings in one email, or to every login" do
    AppSetting.set("direct.request_emails", "one@example.com, two@example.com, oops")
    perform_enqueued_jobs { ask }
    assert_equal %w[one@example.com two@example.com], ActionMailer::Base.deliveries.last.to

    AppSetting.set("direct.request_emails", "")
    perform_enqueued_jobs { ask }
    assert_equal User.active.pluck(:email), ActionMailer::Base.deliveries.last.to
  end

  test "a request is one email to us, and replies go to the buyer" do
    assert_enqueued_emails(1) { ask }
    assert_redirected_to storefront_game_path(@game)
    perform_enqueued_jobs

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "sam@example.com" ], mail.reply_to
    assert_equal "Sam Buyer wants all 3 seats for Denver Nuggets, #{@game.game_date.strftime("%b %-d")}", mail.subject
    assert_match "all 3, at $165 each = $495", mail.text_part.body.to_s
    assert_match "O'Neal & sons", mail.text_part.body.to_s
    assert_no_match "<script>", mail.html_part.body.to_s
  end

  test "bad requests are explained, and bots get nowhere" do
    assert_no_enqueued_emails do
      ask(email: "nope")
      assert_response :unprocessable_entity
      assert_select "[role=alert]", /Email doesn't look right/
      post storefront_game_path(@game), params: { website: "http://spam", ticket_request: { name: "x" } }
      assert_response :redirect
      post storefront_game_path(@game)
      assert_response :unprocessable_entity
    end
  end

  test "an approved buyer's game leaves the page, and comes back if they're released" do
    ask
    request = TicketRequest.sole
    assert_equal [ @game, 3, 165, "pending" ], [ request.game, request.seats, request.price_per_ticket, request.status ]

    request.update!(status: "approved")
    get storefront_path
    assert_select "[data-offer]", count: 0
    get storefront_game_path(@game)
    assert_redirected_to storefront_path

    request.decline!(user: users(:admin))
    get storefront_path
    assert_select "[data-offer='#{@game.id}']"
  end

  test "one visitor can't flood us" do
    assert_enqueued_emails(5) { 7.times { ask } }
    assert_redirected_to storefront_path
  end

  test "a game that isn't for sale goes back to the list" do
    [ games(:current_past).id, 0, "x" ].each do |id|
      get storefront_game_path(id)
      assert_redirected_to storefront_path
    end
  end

  private

  def list(game, all_in)
    game.listings.create!(seat_numbers: [ 1, 2, 3 ], platform: "ticketmaster", ask_price: all_in,
                          ask_price_basis: "buyer_all_in", verified_at: Time.current)
  end

  def ask(**attrs)
    post storefront_game_path(@game), params: { ticket_request: { name: "Sam\nBuyer", email: "sam@example.com",
                                                                  message: "O'Neal & sons <script>" }.merge(attrs) }
  end
end
