module Listings
  # A game's listed seats as the public ticket page offers them: our list
  # price plus the direct markup (Settings, 10% by default), next to what the
  # same seats cost on Ticketmaster with fees. It reads our listings, so
  # listing, repricing, selling or holding seats updates the page by itself.
  # The seats sell only as a set (Duggan, 2026-12-27), never one or two of three.
  class DirectOffer
    attr_reader :game, :listing

    def self.all(season, now: Time.current)
      return [] unless season

      markup = AppSetting.get("direct.markup_pct")
      multiplier = Market::FeeModel.current_multiplier
      # An approved buyer is paying for these; they come back if released.
      promised = TicketRequest.approved.select(:game_id)
      season.games.upcoming.where.not(id: promised).includes(:opponent, :tickets, :listings, :season).order(:tipoff_at)
            .reject { |game| game.tipoff_at && game.tipoff_at <= now }
            .flat_map { |game| for_game(game, markup: markup, multiplier: multiplier) }
    end

    def self.for_game(game, markup:, multiplier:)
      offers = game.listings.select { |l| l.active? && l.listing? && l.open_seats.any? }
                   .map { |l| new(game: game, listing: l, markup: markup, multiplier: multiplier) }
      # One offer a game: its cheapest listing, like the pricing board.
      offers.min_by(&:price).then { |offer| offer ? [ offer ] : [] }
    end

    def initialize(game:, listing:, markup:, multiplier:)
      @game = game
      @listing = listing
      @markup = markup
      @multiplier = multiplier
    end

    def seats = listing.open_seats.size
    def together? = listing.open_seats.sort.each_cons(2).all? { |a, b| b == a + 1 }
    def list_price = listing.list_price(@multiplier) || listing.ask_price.to_f

    # Whole dollars per ticket.
    def price = (list_price.to_d * (1 + (@markup.to_d / 100))).round.to_i

    def total = price * seats

    # What a buyer pays on Ticketmaster per ticket, when it's more than ours.
    def ticketmaster_price
      return unless listing.platform == "ticketmaster"

      all_in = Market::Assessment.listing_all_in(listing, @multiplier).round
      all_in if all_in > price
    end

    def savings = ticketmaster_price && ticketmaster_price - price
  end
end
