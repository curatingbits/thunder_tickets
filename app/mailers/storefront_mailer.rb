# Someone asked for seats on the public ticket page. Replying answers them.
class StorefrontMailer < ApplicationMailer
  helper StatusChipHelper

  def ticket_request
    @game = params[:game]
    @request = params[:request].with_indifferent_access
    @price = params[:price]
    @seats = params[:seats]

    mail(
      to: params[:to],
      reply_to: email_address_with_name(@request[:email], @request[:name]),
      subject: "#{@request[:name]} wants all #{@seats} seats for #{@game.opponent.name}, #{@game.game_date.strftime("%b %-d")}"
    )
  end
end
