# The public ticket page: what we have listed, at our direct price, and a form
# to ask for seats. Deliberately not ApplicationController: no login, nothing
# from the signed-in app, and no browser check, because shared links often
# open inside other apps.
class StorefrontController < ActionController::Base
  layout "storefront"

  # Rails.cache is a null store in tests, which would make every limit a no-op.
  RATE_STORE = Rails.env.test? ? ActiveSupport::Cache::MemoryStore.new : Rails.cache

  rate_limit to: 5, within: 10.minutes, only: :create, store: RATE_STORE, name: "visitor", with: -> { too_many }
  # Everyone together, so a flood can't fill our inboxes.
  rate_limit to: 60, within: 1.day, only: :create, store: RATE_STORE, name: "everyone", by: -> { "all" }, with: -> { too_many }

  before_action :load_offers
  before_action :load_offer, only: %i[show create]

  def index
  end

  def show
    @ticket_request = TicketRequest.new
  end

  def create
    @ticket_request = TicketRequest.new(request_params)
    # A field people can't see: only bots fill it in. They get the same answer.
    return sent if params[:website].present?
    return render(:show, status: :unprocessable_entity) unless @ticket_request.valid?

    StorefrontMailer.with(to: recipients, game: @offer.game, request: @ticket_request.attributes,
                          price: @offer.price, seats: @offer.seats).ticket_request.deliver_later
    sent
  end

  private

  def load_offers
    @season = Season.find_by(is_current: true)
    @offers = Listings::DirectOffer.all(@season)
  end

  def load_offer
    @offer = @offers.find { |offer| offer.game.id.to_s == params[:id] }
    redirect_to storefront_path, alert: "Those seats aren't available any more. Here's what we have." unless @offer
  end

  def request_params
    params.fetch(:ticket_request, {}).permit(:name, :email, :phone, :message)
  end

  # One email to all of us, so each sees who else has it.
  def recipients
    chosen = AppSetting.get("direct.request_emails").to_s.split(",").map(&:strip).grep(URI::MailTo::EMAIL_REGEXP)
    chosen.presence || User.active.order(:id).pluck(:email)
  end

  def sent
    redirect_to storefront_game_path(@offer.game), notice: "Got it. We'll email you to confirm the seats and sort out payment."
  end

  def too_many
    redirect_to storefront_path, alert: "That's a lot of requests. Please try again later."
  end
end
