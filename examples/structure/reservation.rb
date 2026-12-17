class Reservation
  def reserve(available, requested)
    return :full if requested > available

    available - requested
  end
end
