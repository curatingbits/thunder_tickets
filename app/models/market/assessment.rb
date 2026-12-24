module Market
  # Is our asking price in line with the market? Uses the live listing
  # status, so an unconfirmed listing is never judged as if it were real.
  module Assessment
    LABELS = {
      "overpriced" => "Overpriced",
      "underpriced" => "Underpriced",
      "raise" => "Raise price",
      "lower" => "Lower price",
      "competitive" => "On target",
      "not_listed" => "Not listed",
      "needs_verification" => "Needs verification",
      "insufficient_data" => "Insufficient data"
    }.freeze

    # Inside the market range, how far our price may sit from the
    # recommended all-in before it's worth changing.
    TARGET_TOLERANCE = 0.05

    module_function

    # Far off market is overpriced/underpriced. Inside the market range, a
    # recommendation (target_all_in) decides: raise, lower, or on target.
    # "competitive" here means on target, not the competitive strategy.
    def call(listing_status:, our_all_in:, market_value:, confidence:, settings:, target_all_in: nil)
      return if listing_status.open_seats.empty? || listing_status.status.in?(%i[reserved unsold])
      return "not_listed" if listing_status.status == :not_listed
      return "needs_verification" if listing_status.status == :needs_verification || our_all_in.nil?
      return "insufficient_data" if market_value.nil? || confidence < 25

      ratio = our_all_in / market_value
      if ratio > 1 + (settings.overpriced_pct / 100.0) then "overpriced"
      elsif ratio < 1 - (settings.underpriced_pct / 100.0) then "underpriced"
      else against_target(our_all_in, target_all_in)
      end
    end

    def against_target(our_all_in, target_all_in)
      return "competitive" if target_all_in.nil? || target_all_in.to_f <= 0

      ratio = our_all_in / target_all_in.to_f
      if ratio < 1 - TARGET_TOLERANCE then "raise"
      elsif ratio > 1 + TARGET_TOLERANCE then "lower"
      else "competitive"
      end
    end

    # Our asking price on the all-in basis the market is read in: the lowest
    # active listing, converted from list price if that's how it was entered.
    def our_all_in(listing_status, multiplier)
      listing_status.listings.select(&:listing?).map { |listing| listing_all_in(listing, multiplier) }.min
    end

    # The list price of that same listing: the number we entered.
    def our_list(listing_status, multiplier)
      listing_status.listings.select(&:listing?).min_by { |listing| listing_all_in(listing, multiplier) }&.list_price(multiplier)
    end

    def listing_all_in(listing, multiplier)
      listing.all_in_price? ? listing.ask_price.to_f : FeeModel.all_in(listing.ask_price.to_f, multiplier)
    end
  end
end
