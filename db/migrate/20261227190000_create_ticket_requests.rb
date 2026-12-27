# Buyers' requests from the public ticket page, with the price they were
# shown. A game can have only one approved request at a time.
class CreateTicketRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :ticket_requests do |t|
      t.references :game, null: false, foreign_key: true
      t.string :name, null: false
      t.string :email, null: false
      t.string :phone
      t.text :message
      t.integer :seats, null: false
      t.integer :price_per_ticket, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :decided_at
      t.references :decided_by, foreign_key: { to_table: :users }
      t.timestamps

      t.index :game_id, unique: true, where: "status = 'approved'", name: "index_ticket_requests_one_approved_per_game"
      t.check_constraint "status IN ('pending', 'approved', 'declined')", name: "ticket_requests_status"
      t.check_constraint "seats > 0 AND price_per_ticket > 0", name: "ticket_requests_positive"
    end
  end
end
