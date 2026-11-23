# Update prices' quick choice becomes the next 4 unsold games ("next"). Until
# now it was the next 7 days ("soon"), but on 2026-11-22 that week held only
# a game we'd sold, so the Pricing board never changed. Earlier "soon"
# requests keep their scope.
class AllowNextUnsoldResearchRequests < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :research_requests, "scope IN ('soon', 'all')", name: "research_requests_scope"
    add_check_constraint :research_requests, "scope IN ('soon', 'next', 'all')", name: "research_requests_scope"
  end
end
