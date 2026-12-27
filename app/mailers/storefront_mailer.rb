# Email about the public ticket page: requests to us, approvals to buyers.
class StorefrontMailer < ApplicationMailer
  helper StatusChipHelper

  before_action { @request = params[:request] }
  before_action { @game = @request.game }

  # To us. Replying answers the buyer.
  def ticket_request
    mail(
      to: TicketRequest.notify_emails,
      reply_to: email_address_with_name(@request.email, @request.name),
      subject: "#{@request.name} wants all #{@request.seats} seats for #{@game.opponent.name}, #{@game.game_date.strftime("%b %-d")}"
    )
  end

  # To the buyer, with our copy. Their reply comes to all of us.
  def approved
    @venmo_handle = TicketRequest.venmo_handle || raise("No Venmo username in Settings")
    @payee = AppSetting.get("settlement.partner_name")
    @note = "Thunder vs #{@game.opponent.name}, #{@game.game_date.strftime("%b %-d")}"
    @venmo_url = "https://venmo.com/#{@venmo_handle}?#{{ txn: "pay", amount: @request.total, note: @note }.to_query}"

    mail(
      from: email_address_with_name(default_params[:from], "MADR Tickets"),
      to: email_address_with_name(@request.email, @request.name),
      bcc: TicketRequest.notify_emails,
      reply_to: TicketRequest.notify_emails,
      subject: "Your Thunder tickets: #{@game.opponent.name}, #{@game.game_date.strftime("%b %-d")}"
    )
  end
end
