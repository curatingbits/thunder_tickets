# Tunable thresholds. Every setting has a default in DEFINITIONS; a row is
# stored only once someone changes it, and nil means "use the default".
class AppSetting < ApplicationRecord
  Definition = Data.define(:key, :type, :default, :label, :help)

  DEFINITIONS = [
    Definition.new("pricing.overpriced_pct", :decimal, 15,
                   "Overpriced when our price is above market by more than (%)", nil),
    Definition.new("pricing.underpriced_pct", :decimal, 15,
                   "Underpriced when our price is below market by more than (%)", nil),
    Definition.new("pricing.buyer_fee_multiplier", :decimal, BigDecimal("1.215"),
                   "Buyer's all-in price ÷ our list price",
                   "Re-checked on every scan; this is the fallback when a scan can't confirm it."),
    Definition.new("pricing.seller_fee_pct", :decimal, nil,
                   "Ticketmaster seller fee (%)",
                   "Leave blank until known. Payouts are estimated only from this or from sales linked to listings."),
    Definition.new("direct.markup_pct", :decimal, 10,
                   "Public ticket page: our price above our Ticketmaster list price (%)",
                   "Buyers there skip Ticketmaster's fees, so up to about 20% is still cheaper for them."),
    Definition.new("direct.request_emails", :string, nil,
                   "Public ticket page: who gets buyers' requests (emails, comma-separated)",
                   "Leave blank to email everyone with a login."),
    Definition.new("direct.venmo_handle", :string, nil,
                   "Public ticket page: Mark's Venmo username",
                   "Goes in the email approved buyers get, telling them where to pay. Without the @."),
    Definition.new("pricing.comparable_sections", :string, "102,120",
                   "Sections next to ours (comma-separated)", nil),
    Definition.new("pricing.context_sections", :string, "119",
                   "Sections read for context only (comma-separated)",
                   "Shown on the seat map; never used in the market value."),
    Definition.new("pricing.row_premium_default", :decimal, BigDecimal("1.45"),
                   "Rows near ours vs the section's typical price",
                   "Used until 8 games of history let the app measure it."),
    Definition.new("pricing.prior_weight", :decimal, 2,
                   "How strongly sparse comparables lean on the section's typical price", nil),
    Definition.new("settlement.partner_name", :string, "Mark Augspurger",
                   "Partner who pays out (as named on Venmo)", nil),
    Definition.new("settlement.owner_name", :string, "Duggan",
                   "Who the partner pays", nil),
    Definition.new("settlement.auto_match_min", :integer, 85,
                   "Match score needed to settle a payment automatically (0-100)",
                   "Anything below goes to the review queue.")
  ].index_by(&:key).freeze

  belongs_to :updated_by, class_name: "User", optional: true

  validates :key, presence: true, uniqueness: true, inclusion: { in: DEFINITIONS.keys }

  def self.get(key)
    values.fetch(key)
  end

  # Every setting with defaults filled in, from one small query. Not cached:
  # callers that need several (Market::Settings) read this once.
  def self.values
    stored = stored_values
    DEFINITIONS.transform_values do |definition|
      raw = stored[definition.key]
      raw.nil? ? definition.default : cast(definition, raw)
    end
  end

  def self.set(key, value, user: nil)
    definition = DEFINITIONS.fetch(key)
    setting = find_or_initialize_by(key: key)
    setting.update!(value: value.to_s.strip.presence && cast(definition, value).to_s, updated_by: user)
  end

  def self.stored_values
    pluck(:key, :value).to_h
  end

  def self.cast(definition, value)
    return if value.nil? || value.to_s.strip.empty?

    case definition.type
    when :decimal then BigDecimal(value.to_s)
    when :integer then Integer(value.to_s)
    else value.to_s.strip
    end
  end
end
