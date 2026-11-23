require "test_helper"

# Update prices on the Pricing page, and the research panel it lives in.
class ResearchRequestsControllerTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "research_panel" }.freeze

  setup do
    travel_to Time.zone.local(2026, 11, 21, 14)
    @user = sign_in
    seasons(:current).games.create!(game_number: 901, game_date: Date.new(2026, 11, 23), opponent: teams(:rockets),
                                    cost_per_ticket: 100, parking_cost: 10, game_type: "regular")
  end

  def run!(key, status: "running", finished_at: nil)
    ImportRun.create!(kind: "market_research", source: "ticketmaster_browser", key: key, status: status,
                      started_at: 10.minutes.ago, last_activity_at: Time.current, finished_at: finished_at)
  end

  test "Pricing offers Update prices: the next 4 unsold games or all games, with which and how long" do
    unsold = ResearchRequest.target_games("next", season: seasons(:current)).to_a
    all = ResearchRequest.target_count("all", season: seasons(:current))
    get pricing_path

    assert_select "turbo-frame#research_panel[data-controller='research-panel']" do
      assert_select "[data-research-state='idle']"
      assert_select "a[href='#{import_runs_path}'][data-turbo-frame='_top']"
      assert_select "details[data-research-update] summary", /Update prices/
      assert_select "form[action='#{research_requests_path}'] input[name='scope'][value='next']"
      assert_select "button[data-research-scope='next']",
                    /Next 4 unsold games\s+Nov 23 – #{unsold.last.game_date.strftime('%b %-d')} · about 10 min/
      assert_select "button[data-research-scope='all']", /All games\s+#{all} games · about \d+ min/
    end
  end

  test "with nothing left to sell, the quick choice is off" do
    seasons(:current).games.upcoming.each do |game|
      (1..3).each { |seat| game.tickets.create!(seat_number: seat, sale_price: 200, sold_at: 1.day.ago) }
    end
    get pricing_path

    assert_select "button[data-research-scope='next'][disabled]", /no unsold games/
    assert_select "button[data-research-scope='all']:not([disabled])"
  end

  test "pressing it asks Duggan's computer; the panel waits with Cancel" do
    post research_requests_path, params: { scope: "next" }, headers: FRAME
    assert_redirected_to research_requests_path
    request = ResearchRequest.last
    assert_equal [ @user, "next", "pending" ], [ request.user, request.scope, request.status ]

    get research_requests_path, headers: FRAME
    assert_select "turbo-frame#research_panel [data-research-state='pending']", /Waiting for Duggan's computer/
    assert_select "[data-research-state='pending']", /Next 4 unsold games, asked for by #{@user.name}/
    assert_select "form[action='#{cancel_research_request_path(request)}']"
    assert_select "[data-research-update]", count: 0

    post cancel_research_request_path(request), headers: FRAME
    assert_redirected_to research_requests_path
    assert_equal "cancelled", request.reload.status
  end

  test "a second request while one waits is turned away, saying why" do
    ResearchRequest.request!(user: @user, scope: "all")

    post research_requests_path, params: { scope: "next" }, headers: FRAME
    assert_response :unprocessable_entity
    assert_select "[role='alert']", /already waiting/
    assert_equal 1, ResearchRequest.count
  end

  test "outside the panel's frame it goes back to Pricing" do
    post research_requests_path, params: { scope: "all" }
    assert_redirected_to pricing_path
    assert_equal "all", ResearchRequest.last.scope
  end

  test "while research runs, the panel shows how far it's got and who asked" do
    request = ResearchRequest.request!(user: @user, scope: "next")
    ResearchRequest.claim!(client_id: "quattro-requests")
    get research_requests_path, headers: FRAME
    assert_select "[data-research-state='starting']", /Starting on Duggan's computer/

    run!(request.run_key)
    of = ResearchRequest.target_count("next", season: seasons(:current))
    get pricing_path
    assert_select "[data-research-state='running']" do
      assert_select "p", /Researching prices: 0 of #{of} games read/
      assert_select "p", /Next 4 unsold games, asked for by #{@user.name}/
      assert_select "[role='progressbar'][aria-valuenow='0'][aria-valuemax='#{of}']"
    end
  end

  test "afterwards the panel says what the update read and who asked" do
    request = ResearchRequest.request!(user: @user, scope: "next")
    ResearchRequest.claim!(client_id: "quattro-requests")
    run = run!(request.run_key, status: "completed", finished_at: 2.minutes.ago)
    game = seasons(:current).games.find_by!(game_number: 901)
    MarketSnapshot.create!(import_run: run, game: game, captured_at: 3.minutes.ago, days_to_game: 2, payload_digest: SecureRandom.hex,
                           engine_version: "1", buyer_fee_multiplier: 1.215, fee_verified: true, market_value: 250,
                           competitive_price: 225, premium_price: 275, recommended_strategy: "market",
                           recommended_list_price: 206, confidence: 80, section_count: 8,
                           confidence_breakdown: { "depth" => 40, "proximity" => 15, "consistency" => 10, "anchor" => 10, "coverage" => 10 })
    get pricing_path

    assert_select "[data-research-state='idle']" do
      assert_select "a[data-research-last-run]", /Last research: completed, 2 minutes ago · 1 game read \(Nov 23\)/
      assert_select "p", /Update prices: Next 4 unsold games, asked for by #{@user.name}/
    end
  end

  test "a page from before the change, still offering the next 7 days, gets the new choices" do
    post research_requests_path, params: { scope: "soon" }, headers: FRAME

    assert_response :unprocessable_entity
    assert_select "[role='alert']", "Choose Next 4 unsold games or All games."
    assert_select "button[data-research-scope='next']"
    assert_equal 0, ResearchRequest.count
  end

  test "the scheduled research shows the same way" do
    run!("tm-2026-11-21")
    get pricing_path
    assert_select "[data-research-state='running']", /The scheduled research/
  end

  test "after a Ticketmaster block, the choices give way to when updates resume" do
    run!("tm-2026-11-21", status: "blocked", finished_at: 2.hours.ago)
    get pricing_path

    assert_select "[data-research-unavailable]", /paused until Sun 12:00 PM/
    assert_select "[data-research-update]", count: 0
  end

  test "the last request's problem stays on the panel for a while" do
    ResearchRequest.request!(user: @user, scope: "next")
    travel 61.minutes
    get pricing_path

    assert_select "[data-research-note]", /didn't pick it up within an hour/
    assert_select "[data-research-update]"
  end

  test "signed out, nothing can be asked for" do
    delete logout_path
    post research_requests_path, params: { scope: "next" }

    assert_redirected_to login_path
    assert_equal 0, ResearchRequest.count
  end
end
