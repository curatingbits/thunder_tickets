require "test_helper"

class ResearchRequestTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 11, 21, 14) # a Saturday
    @user = users(:admin)
  end

  def run!(key, status: "running", started_at: Time.current, finished_at: nil)
    ImportRun.create!(kind: "market_research", source: "ticketmaster_browser", key: key, status: status,
                      started_at: started_at, last_activity_at: Time.current, finished_at: finished_at)
  end

  def claimed_request(scope = "next")
    request = ResearchRequest.request!(user: @user, scope: scope)
    ResearchRequest.claim!(client_id: "quattro-requests")
    request.reload
  end

  test "a request waits for the computer, and a second can't be made meanwhile" do
    request = ResearchRequest.request!(user: @user, scope: "next")

    assert_equal [ "pending", "pending" ], [ request.status, request.state ]
    assert_equal "tm-req-#{request.id}", request.run_key
    error = assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "all") }
    assert_match "already waiting for Duggan's computer", error.message
  end

  test "only the next 4 unsold games or all games; the old next 7 days keeps its label" do
    assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "everything") }
    error = assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "soon") }
    assert_equal "Choose Next 4 unsold games or All games.", error.message

    request = ResearchRequest.request!(user: @user, scope: "next")
    assert_equal [ "Next 4 unsold games", "/api/v1/research_targets?request=#{request.id}" ],
                 [ request.scope_label, request.targets_path ]

    request.update_columns(scope: "soon") # as asked for before 2026-11-22
    ResearchRequest.claim!(client_id: "quattro-requests")
    request.reload.fail!("research-window: Hyprland isn't running")
    assert_equal [ "Next 7 days", "failed" ], [ request.scope_label, request.state ]
  end

  test "a request the computer doesn't pick up within an hour lapses, and stops holding the button" do
    old = ResearchRequest.request!(user: @user, scope: "next")
    travel 61.minutes

    assert_equal "expired", old.state
    assert_equal Time.zone.local(2026, 11, 21, 15), old.settled_at
    assert_nil ResearchRequest.unavailable_reason
    fresh = ResearchRequest.request!(user: @user, scope: "all")
    assert_equal "expired", old.reload.status, "making a new one settles the old one"
    assert_equal "pending", fresh.state
  end

  test "the computer claims the oldest waiting request, but not while research is running" do
    request = ResearchRequest.request!(user: @user, scope: "next")
    scheduled = run!("tm-2026-11-21")

    claimed, why = ResearchRequest.claim!(client_id: "quattro-requests")
    assert_nil claimed
    assert_match "already running (tm-2026-11-21)", why
    assert_equal "pending", request.reload.status

    scheduled.update!(status: "completed", finished_at: Time.current)
    claimed, = ResearchRequest.claim!(client_id: "quattro-requests")
    assert_equal request, claimed
    assert_equal [ "claimed", "quattro-requests", "starting" ], [ claimed.status, claimed.client_id, claimed.state ]
    assert_equal [ nil, "nothing is waiting" ], ResearchRequest.claim!(client_id: "quattro-requests")
  end

  test "the run started with its key takes it from starting to running to finished" do
    request = claimed_request("all")
    assert_match "starting on Duggan's computer", ResearchRequest.unavailable_reason

    run = run!(request.run_key)
    assert_equal "running", request.reload.state
    assert_nil request.settled_at
    assert_equal "Research is already running.", ResearchRequest.unavailable_reason
    assert_equal request, ResearchRequest.for_run(run)

    run.update!(status: "completed", finished_at: Time.current)
    assert_equal "finished", request.reload.state
    assert_equal run.finished_at, request.settled_at
  end

  test "a claimed request whose run never appears didn't start, and stops holding the button" do
    request = claimed_request
    travel 16.minutes

    assert_equal "did_not_start", request.reload.state
    assert_nil ResearchRequest.unavailable_reason
    ResearchRequest.expire_stale!
    assert_equal [ "failed", "Duggan's computer didn't start the research." ], [ request.reload.status, request.error ]
  end

  test "a run that stops checking in has stopped, and the button comes back" do
    request = claimed_request
    run!(request.run_key)
    travel ImportRun::LEASE + 1.minute

    assert_equal "stopped", request.reload.state
    assert_nil ResearchRequest.unavailable_reason
  end

  test "updates pause for a day after Ticketmaster blocks a run" do
    run!("tm-2026-11-21", status: "blocked", started_at: 3.hours.ago, finished_at: 2.hours.ago)

    error = assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "next") }
    assert_match "paused until Sun 12:00 PM", error.message
    travel 22.hours
    assert ResearchRequest.unavailable_reason
    travel 1.minute
    assert_nil ResearchRequest.unavailable_reason
  end

  test "a block after the request was made lapses it instead of starting it" do
    request = ResearchRequest.request!(user: @user, scope: "next")
    run!("tm-2026-11-21", status: "blocked", finished_at: Time.current)

    assert_equal [ nil, "Ticketmaster blocked a run, so updates are paused" ], ResearchRequest.claim!(client_id: "q")
    assert_equal "expired", request.reload.status
    assert_match "blocked", request.error
  end

  test "two Update prices runs a day; scheduled runs and requests that never ran don't count" do
    run!("tm-2026-11-21", status: "completed", finished_at: Time.current)
    ResearchRequest.request!(user: @user, scope: "next").cancel!
    2.times do
      request = claimed_request
      run!(request.run_key, status: "completed", finished_at: Time.current)
    end

    error = assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "all") }
    assert_match "2 updates have already run today", error.message
    travel_to Time.zone.local(2026, 11, 22, 0, 5)
    assert_nil ResearchRequest.unavailable_reason
  end

  test "only a waiting request can be cancelled" do
    request = ResearchRequest.request!(user: @user, scope: "next")
    request.cancel!

    assert_equal "cancelled", request.reload.state
    assert_raises(ResearchRequest::Refused) { request.cancel! }
    assert_raises(ResearchRequest::Refused) { claimed_request.cancel! }
  end

  test "the computer can say it couldn't start what it claimed" do
    request = claimed_request
    request.fail!("research-window: Hyprland isn't running")

    assert_equal [ "failed", "research-window: Hyprland isn't running" ], [ request.state, request.error ]
    assert_raises(ResearchRequest::Refused) { request.fail!("again") }
    assert_raises(ResearchRequest::Refused) { ResearchRequest.request!(user: @user, scope: "all").fail!("not claimed") }
  end

  test "the next 4 unsold games are the first four Pricing lists as unsold, passing over games we've sold" do
    season = seasons(:current)
    game = ->(number, date) do
      season.games.create!(game_number: number, game_date: Date.iso8601(date), opponent: teams(:rockets),
                           cost_per_ticket: 100, parking_cost: 10, game_type: "regular")
    end
    sold = game.(900, "2026-11-25") # the only game in the next 7 days, as on 2026-11-22
    (1..3).each { |seat| sold.tickets.create!(seat_number: seat, sale_price: 200, sold_at: 1.week.ago) }
    unsold = [ game.(901, "2026-12-13"), game.(902, "2026-12-16"), game.(903, "2026-12-22"), game.(904, "2026-12-31") ]
    game.(905, "2027-01-02")

    assert_equal unsold, ResearchRequest.target_games("next", season: season).to_a
    assert_equal Market::Board.new(season).shown_rows.select(&:unsold?).first(4).map(&:game), unsold
    assert_equal [ sold ], ResearchRequest.target_games("soon", season: season).to_a, "the mid-week rescan still reads its week"
    assert_equal season.games.upcoming.count, ResearchRequest.target_count("all", season: season)
  end
end
