# Someone asking for a game's seats on the public ticket page. First come,
# first served: they're listed in the order they arrived, and we approve one.
# Approving emails the buyer how to pay Mark on Venmo and takes the game off
# the public page. Declining an approved one (they never paid) puts it back.
class TicketRequest < ApplicationRecord
  STATUSES = %w[pending approved declined].freeze
  VENMO_HANDLE = /\A[A-Za-z0-9_-]{5,30}\z/

  Refused = Class.new(StandardError)

  belongs_to :game
  belongs_to :decided_by, class_name: "User", optional: true

  # One line each, so nothing typed here can break an email header.
  normalizes :name, :email, :phone, with: ->(value) { value.squish }

  validates :name, presence: { message: "is needed" }, length: { maximum: 80 }
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "doesn't look right" }, length: { maximum: 200 }
  validates :phone, length: { maximum: 40 }
  validates :message, length: { maximum: 1000 }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }
  scope :approved, -> { where(status: "approved") }
  scope :oldest_first, -> { order(:created_at, :id) }
  # Requests for games still to come that someone may need to act on.
  scope :open_now, -> { where(status: %w[pending approved]).joins(:game).merge(Game.where(game_date: Date.current..)) }

  # The people who hear about requests: Settings, or everyone with a login.
  def self.notify_emails
    chosen = AppSetting.get("direct.request_emails").to_s.split(",").map(&:strip).grep(URI::MailTo::EMAIL_REGEXP)
    chosen.presence || User.active.order(:id).pluck(:email)
  end

  # Without the @, or nil when it's missing or isn't a handle.
  def self.venmo_handle
    AppSetting.get("direct.venmo_handle").to_s.strip.delete_prefix("@")[VENMO_HANDLE]
  end

  def pending? = status == "pending"
  def approved? = status == "approved"
  def total = price_per_ticket * seats

  def approve!(user:)
    raise Refused, "Add Mark's Venmo username in Settings first." unless self.class.venmo_handle

    with_lock do
      raise Refused, "That request was already handled." unless pending?
      raise Refused, "Those seats have been sold." if game.tickets_available < seats
      raise Refused, "That game has already been played." if game.game_date < Date.current

      update!(status: "approved", decided_at: Time.current, decided_by: user)
    end
    StorefrontMailer.with(request: self).approved.deliver_later
  rescue ActiveRecord::RecordNotUnique
    raise Refused, "Someone else is already approved for that game. Release them first."
  end

  def decline!(user:)
    with_lock do
      raise Refused, "That request was already handled." if status == "declined"

      update!(status: "declined", decided_at: Time.current, decided_by: user)
    end
  end
end
