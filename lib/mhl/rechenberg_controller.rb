module MHL
  # Adapts the mutation strength of a GeneticAlgorithmSolver (to be passed as
  # its :controller option) with Rechenberg's 1/5 success rule: every
  # `generations` generations, if the best fitness improved in more than
  # `threshold` of them (1/5 by default), the mutation strength is multiplied
  # by TAU (larger mutations, to explore more); otherwise it is divided by TAU
  # (smaller mutations, to refine the current solutions). The strength stays
  # within the range of the solver (see
  # GeneticAlgorithmSolver#mutation_strength_range).
  #
  # It works with integer (with :delta mutation), real and bitstring
  # genotypes (see GeneticAlgorithmSolver#mutation_strength).
  #
  # NOTE: before version 0.5.1, it adapted mutation_probability in the
  # opposite direction (it made integer mutations smaller after successful
  # generations), and worked only with integer genotypes.
  class RechenbergController

    DEFAULT_THRESHOLD = 1.0/5.0
    TAU = 1.10
    # bounds of the mutation probability of integer genotypes (see
    # GeneticAlgorithmSolver#mutation_strength_range)
    P_M_MAX = 0.99
    P_M_MIN = 0.01

    attr_reader :threshold, :generations

    def initialize(generations=5, threshold=DEFAULT_THRESHOLD, logger=nil)
      unless threshold > 0.0 and threshold < 1.0
        raise ArgumentError, "The threshold parameter must be in the (0.0,1.0) range!"
      end
      @generations = generations
      @threshold   = threshold
      @logger      = logger
      @history     = []
    end

    def call(solver, best)
      @history << best

      return unless @history.size > @generations

      # ratio of the generations in which the best fitness improved
      successes = @history.each_cons(2).count { |previous, current| current[:fitness] > previous[:fitness] }
      ratio = successes / (@history.size - 1).to_f

      old_strength = solver.mutation_strength
      range = solver.mutation_strength_range
      if ratio > @threshold
        # enough improvements: explore more, with larger mutations
        new_strength = [old_strength * TAU, range.max].min
        @logger&.info "increasing mutation strength from #{old_strength} to #{new_strength}"
      else
        # not enough improvements: refine, with smaller mutations
        new_strength = [old_strength / TAU, range.min].max
        @logger&.info "decreasing mutation strength from #{old_strength} to #{new_strength}"
      end
      solver.mutation_strength = new_strength

      # start a new observation period from the last best
      @history.shift(@history.size - 1)
    end
  end

end
