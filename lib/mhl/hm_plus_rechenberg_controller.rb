require 'mhl/rechenberg_controller'

module MHL
  # Hypermutation followed by Rechenberg's 1/5 success rule: after a reset
  # (see reset_mutation_strength), the mutation strength is kept for keep_for
  # generations (default 10), and then adapted by a RechenbergController,
  # configured with the generations:, threshold: and factor: options (see
  # RechenbergController).
  class HyperMutationPlusRechenbergController
    DEFAULT_HM_GENERATIONS = 10

    def initialize(params={})
      @opts = { keep_for: DEFAULT_HM_GENERATIONS }.merge!(params)
      @rc = new_rechenberg_controller
      @gen = @gens_from_last_reset = 1
    end

    def call(solver, best)
      if @pending_reset
        # set the mutation strength (or probability) to the HM value
        attribute, value = @pending_reset
        solver.public_send(:"#{attribute}=", value)

        # reinitialize controller
        @rc = new_rechenberg_controller

        # reinitialize counter of generations from last reset
        @gens_from_last_reset = 0

        # undefine pending_reset
        # NOTE: not sure if we should we go as far as calling
        # remove_instance_variable(:@pending_reset) here
        @pending_reset = nil
      end

      # do nothing for the first @opts[:keep_for] generations
      if @gens_from_last_reset > @opts[:keep_for]
        @rc.call(solver, best)
      end

      # update counters
      @gen += 1
      @gens_from_last_reset += 1
    end

    # sets the mutation strength (see GeneticAlgorithmSolver#mutation_strength)
    # at the next generation, e.g., a high value after a change of the
    # environment
    def reset_mutation_strength(value)
      @pending_reset = [:mutation_strength, value]
    end

    # sets the mutation probability (integer genotypes only; the lower the
    # probability, the larger the mutations) at the next generation
    def reset_mutation_probability(value)
      @pending_reset = [:mutation_probability, value]
    end

    private

    def new_rechenberg_controller
      RechenbergController.new(@opts[:generations] || 5,
                               @opts[:threshold] || RechenbergController::DEFAULT_THRESHOLD,
                               factor: @opts[:factor] || RechenbergController::DEFAULT_FACTOR)
    end
  end
end
