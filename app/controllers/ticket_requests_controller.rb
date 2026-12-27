# Buyers' requests from the public ticket page: who asked for which game, in
# the order they asked, and approving or passing on them.
class TicketRequestsController < ApplicationController
  before_action :load_request, only: %i[approve decline]

  def index
    open = TicketRequest.open_now.includes(game: %i[opponent season tickets]).oldest_first.to_a
    @by_game = open.group_by(&:game).sort_by { |game, _| [ game.game_date, game.id ] }
    @earlier = TicketRequest.where.not(id: open.map(&:id)).includes(game: :opponent).order(created_at: :desc).limit(30)
    @venmo_handle = TicketRequest.venmo_handle
  end

  def approve
    @ticket_request.approve!(user: current_user)
    redirect_to ticket_requests_path, notice: "Approved. We've emailed #{@ticket_request.name} how to pay."
  rescue TicketRequest::Refused => e
    redirect_to ticket_requests_path, alert: e.message
  end

  def decline
    released = @ticket_request.approved?
    @ticket_request.decline!(user: current_user)
    redirect_to ticket_requests_path,
                notice: released ? "Released. The seats are back on the public page." : "Passed on #{@ticket_request.name}'s request."
  rescue TicketRequest::Refused => e
    redirect_to ticket_requests_path, alert: e.message
  end

  private

  def load_request
    @ticket_request = TicketRequest.find(params[:id])
  end
end
