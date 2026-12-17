class Reservation
  def self.finish(seats, accepted)
    return :cancelled unless accepted

    seats - 1
  end
end
