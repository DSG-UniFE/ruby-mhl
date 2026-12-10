module MHL
  class GenericParticle
    attr_reader :attractor, :position

    # random: the generator of the random numbers used to move the particle
    # (a Random instance)
    def initialize(initial_position, random: Random.new)
      @position  = initial_position
      @attractor = nil
      @random    = random
    end

    def evaluate(func)
      # calculate particle height
      assign_height(func.call(@position))
    end

    # Sets the height of the particle, computed by evaluating the target
    # function on its position elsewhere (e.g., in a child process), and
    # updates its attractor (if needed).
    def assign_height(height)
      @height = height

      # update particle attractor (if needed)
      return unless @attractor.nil? or @height > @attractor[:height]

      # store a defensive copy of the position to avoid corruption if
      # @position is later mutated in-place
      # (fitness: is the same as height:, for a result format common to all
      # the single-objective solvers)
      @attractor = { height: @height, fitness: @height, position: @position.dup }
    end
  end
end
