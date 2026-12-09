module Settlements
  # Records the sale a payment implies, for a game whose sale was never
  # entered. A payment is the payer's share of the payout, so the payout is
  # the payment divided by the split; it's spread over the seats that were for
  # sale: the game's active listing if there is one, otherwise every unsold
  # seat not on a hold. Each seat gets a whole number of cents, so the sale
  # adds up to exactly what the payment implies.
  #
  # The seats and price are a best guess, so the tickets say where they came
  # from and can be corrected on the game page.
  module SaleRecorder
    class Error < StandardError; end

    module_function

    def record!(payment, game, cents, user: nil)
      raise Error, "amount must be positive" unless cents.positive?
      raise Error, "#{game.opponent.name} already has a sale recorded" if game.tickets.exists?

      seats = seats_for(game)
      raise Error, "no open seats to record a sale on" if seats.empty?

      total = payout_cents(game.season, cents)
      prices = split(total, seats.size)
      by = payment.incoming? ? "partner" : "owner"
      sold_at = [ payment.occurred_on, game.game_date ].min.in_time_zone.change(hour: 12)
      note = "Recorded from #{payment.incoming? ? Settlements.partner_first_name : Settlements.owner_name}'s " \
             "#{ActiveSupport::NumberHelper.number_to_currency(cents / 100.0)} payment on " \
             "#{payment.occurred_on.strftime("%b %-d")}. Check the seats and price."

      Ticket.transaction do
        tickets = seats.zip(prices).map do |seat, price_cents|
          game.tickets.create!(seat_number: seat, sale_price: BigDecimal(price_cents) / 100, payout_received_by: by,
                               section: game.season.seat_section, row: game.season.seat_row, sold_at: sold_at, notes: note)
        end
        Allocator.audit(payment, "recorded_sale",
                        { game_id: game.id, seats: seats, payout_cents: total, received_by: by },
                        "no sale was recorded for #{game.opponent.name} #{game.game_date.strftime("%-m/%-d")}", user, nil)
        tickets
      end
    rescue ActiveRecord::RecordInvalid => e
      raise Error, "couldn't record the sale: #{e.record.errors.full_messages.to_sentence}"
    end

    def seats_for(game)
      sold = game.tickets.pluck(:seat_number)
      listed = game.listings.active.for_sale.flat_map(&:seat_numbers)
      return (listed - sold).sort if listed.any?

      held = game.listings.active.holds.flat_map(&:seat_numbers)
      (1..game.season.num_seats).to_a - sold - held
    end

    # The payout a share implies. At a 50% split that's exactly twice the
    # payment, and the ledger's half-up share of it is the payment again.
    def payout_cents(season, cents)
      (BigDecimal(cents) * 100 / season.partner_split_pct).round(0, BigDecimal::ROUND_HALF_UP).to_i
    end

    # Whole cents per seat, the leftover cents on the first seats.
    def split(total, count)
      base, extra = total.divmod(count)
      Array.new(count) { |i| base + (i < extra ? 1 : 0) }
    end
  end
end
