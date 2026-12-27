# Someone asking for seats on the public ticket page. Not stored: it's
# emailed to us, and we reply to them.
class TicketRequest
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :name, :string
  attribute :email, :string
  attribute :phone, :string
  attribute :quantity, :integer
  attribute :message, :string
  attribute :seats_available, :integer

  # One line each, so nothing typed here can break an email header.
  %i[name email phone].each { |field| define_method(:"#{field}=") { |value| super(value.to_s.squish) } }

  validates :name, presence: { message: "is needed" }, length: { maximum: 80 }
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "doesn't look right" }, length: { maximum: 200 }
  validates :phone, length: { maximum: 40 }
  validates :message, length: { maximum: 1000 }
  validates :quantity, inclusion: { in: ->(request) { 1..request.seats_available.to_i }, message: "isn't available" }
end
