module MHL
  # Adapts the mutation strength of a GeneticAlgorithmSolver (to be passed as
  # its :controller option) with Rechenberg's 1/5 success rule.
  #
  # == The rule
  #
  # Rechenberg derived the rule for evolution strategies [RECHENBERG73], and
  # Schwefel generalized it [SCHWEFEL81]; see also [EIBEN15]. It measures
  # the success rate of mutation over a window of recent trials and:
  # * if the success rate is above 1/5, it increases the mutation strength;
  # * if it is below 1/5, it decreases the mutation strength;
  # * if it is exactly 1/5, it leaves the mutation strength unchanged.
  # The strength changes by a constant factor: Schwefel's classic value is
  # 1 / 0.817 (about 1.22), and [EIBEN15] gives the range 1 to 1 / 0.817.
  #
  # Here, every `generations` generations (default 5), the success rate is
  # compared with `threshold` (default 1/5), and the mutation strength is
  # multiplied or divided by `factor` (default 1.1). The strength stays
  # within the range of the solver (see
  # GeneticAlgorithmSolver#mutation_strength_range). It works with integer
  # (with :delta mutation), real and bitstring genotypes (see
  # GeneticAlgorithmSolver#mutation_strength).
  #
  # == Why it increases the strength after successes
  #
  # It may seem natural to do the opposite: to mutate more when the search
  # stagnates, and less when it improves. Rechenberg's rule is based on how
  # the success rate depends on the size of the steps. Small steps around a
  # good solution succeed often (close to half of the times on a smooth
  # function), but each of them gains little: a high success rate means that
  # the steps are too timid, and that larger ones would progress faster. Large
  # steps instead mostly overshoot, and fail: a low success rate means that
  # the steps are too large, and that the search should refine the current
  # solutions with smaller ones. On his model problems (the sphere and the
  # corridor), Rechenberg showed that progress is fastest at a success rate
  # of about 1/5, and the rule steers the step size towards it.
  #
  # Mutating more after a stagnation does the opposite: it enlarges the steps
  # exactly when they are already too large to succeed, and shrinks them when
  # they are working. In our tests with a real-valued GA (10 dimensions, 300
  # generations, mean of 20 seeds), the 1/5 rule gave better results than no
  # controller on the sphere, Rastrigin and Ackley functions, while the
  # opposite logic (larger mutations below 1/5 successes, smaller ones above
  # 4/5) gave worse results than no controller on all three, including the
  # multimodal ones, where escaping stagnation should help most. Escaping
  # local optima is better left to other mechanisms (e.g., the triggered
  # hypermutation of MHL::Dynamic::HypermutationController after a change of
  # the environment).
  #
  # == How success is measured
  #
  # In evolution strategies, success is measured for each mutation: a
  # mutation succeeds if the offspring is better than its parent. In a GA,
  # with a population and recombination, offspring do not have a single
  # parent, so this controller measures success in a coarser way: a
  # generation succeeds if the best fitness found so far (the global best)
  # improved, and the success rate is the fraction of successful generations
  # in the window. This proxy reacts to the whole population rather than to
  # individual mutations, and it also counts the improvements due to
  # recombination: it is less precise than the original measure, and with
  # small windows it can only take a few values (e.g., 0, 1/5, 2/5, ... with
  # the default window of 5 generations).
  #
  # NOTE: before version 0.5.1, it adapted mutation_probability in the
  # opposite direction (it made integer mutations smaller after successful
  # generations), and worked only with integer genotypes.
  #
  # == References
  #
  # [RECHENBERG73] I. Rechenberg, "Evolutionsstrategie: Optimierung
  # technischer Systeme nach Prinzipien der biologischen Evolution",
  # Frommann-Holzboog, Stuttgart, 1973.
  #
  # [SCHWEFEL81] H.-P. Schwefel, "Numerical Optimization of Computer
  # Models", John Wiley & Sons, Chichester, 1981.
  #
  # [EIBEN15] A. E. Eiben, J. E. Smith, "Introduction to Evolutionary
  # Computing", 2nd Edition, Natural Computing Series, Springer, 2015.
  class RechenbergController

    DEFAULT_THRESHOLD = 1.0/5.0
    # default factor by which the mutation strength changes
    DEFAULT_FACTOR = 1.10
    # (old name of DEFAULT_FACTOR)
    TAU = DEFAULT_FACTOR
    # bounds of the mutation probability of integer genotypes (see
    # GeneticAlgorithmSolver#mutation_strength_range)
    P_M_MAX = 0.99
    P_M_MIN = 0.01

    attr_reader :threshold, :generations, :factor

    # generations: size of the window over which the success rate is measured
    # threshold: success rate that the rule aims at (default 1/5)
    # factor: factor by which the mutation strength changes (default 1.1)
    def initialize(generations=5, threshold=DEFAULT_THRESHOLD, logger=nil, factor: DEFAULT_FACTOR)
      unless generations.is_a?(Integer) and generations > 0
        raise ArgumentError, 'The generations parameter must be a positive integer!'
      end
      unless threshold > 0.0 and threshold < 1.0
        raise ArgumentError, "The threshold parameter must be in the (0.0,1.0) range!"
      end
      unless factor.is_a?(Numeric) and factor > 1.0
        raise ArgumentError, 'The factor parameter must be greater than 1!'
      end
      @generations = generations
      @threshold   = threshold
      @factor      = factor.to_f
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
      # (the success rate is a ratio of small integers, so it can equal the
      # threshold: compare with a tolerance for the rounding of 1/5)
      if (ratio - @threshold).abs <= 1e-9
        # on target: leave the mutation strength unchanged
        @logger&.info "keeping mutation strength at #{old_strength}"
      elsif ratio > @threshold
        # many successes: the steps are too timid, try larger mutations
        new_strength = [old_strength * @factor, range.max].min
        @logger&.info "increasing mutation strength from #{old_strength} to #{new_strength}"
        solver.mutation_strength = new_strength
      else
        # few successes: the steps overshoot, refine with smaller mutations
        new_strength = [old_strength / @factor, range.min].max
        @logger&.info "decreasing mutation strength from #{old_strength} to #{new_strength}"
        solver.mutation_strength = new_strength
      end

      # start a new observation period from the last best
      @history.shift(@history.size - 1)
    end
  end

end
