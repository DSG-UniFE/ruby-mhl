module MHL
  module Dynamic

    # Time-varying contraction-expansion coefficient for QPSO: starts from
    # alpha_start (a high value, e.g. 1.0-1.2, makes particles explore far from
    # their attractors) and decreases linearly to alpha_end (e.g. 0.5, which
    # favors exploitation) over the given number of iterations, remaining
    # constant afterwards. Linearly decreasing alpha is the schedule suggested
    # by [SUN11] for QPSO; here it is restarted every time the environment
    # changes, so that the swarm can escape from the previous optimum.
    #
    # Instances respond to #call(iteration), so they can be passed as the
    # :alpha option of QuantumPSOSolver.
    class AlphaSchedule
      attr_reader :alpha_start, :alpha_end, :iterations

      def initialize(alpha_start: 1.0, alpha_end: 0.5, iterations: 50)
        raise ArgumentError, 'iterations must be positive' unless iterations.to_i > 0
        if [alpha_start, alpha_end].max >= 1.781
          # see GenericSwarmBehavior::DEFAULT_ALPHA
          raise ArgumentError, 'alpha must be lower than e^gamma (~1.781) for QPSO to converge'
        end

        @alpha_start = alpha_start.to_f
        @alpha_end   = alpha_end.to_f
        @iterations  = iterations.to_i
      end

      def call(iteration)
        progress = [(iteration - 1).to_f / @iterations, 1.0].min
        @alpha_start + (@alpha_end - @alpha_start) * progress
      end
    end

    # Hypermutation controller for GeneticAlgorithmSolver (to be passed as its
    # :controller option). For the first `generations` generations it
    # linearly decreases the per-gene mutation rate from rate_start to
    # rate_end, and (for :delta mutations) the mutation probability, i.e. the
    # inverse of the mutation intensity, from probability_start to
    # probability_end. Afterwards, it leaves the control to an optional
    # follow-up controller (e.g., a RechenbergController).
    #
    # This is the classic "triggered hypermutation" response to changes in
    # dynamic environments [COBB90, MORRISON04]: right after a change, a
    # strong mutation increases diversity (exploration), which is then
    # reduced to let the population converge (exploitation).
    class HypermutationController
      def initialize(rate_start:, rate_end:, generations:,
                     probability_start: nil, probability_end: nil,
                     then_controller: nil)
        raise ArgumentError, 'generations must be positive' unless generations.to_i > 0

        @rate_start = rate_start.to_f
        @rate_end   = rate_end.to_f
        @probability_start = probability_start
        @probability_end   = probability_end
        @generations = generations.to_i
        @then_controller = then_controller
        @generation = 0
      end

      # called by the GA solver at the end of every generation
      def call(solver, best)
        @generation += 1

        if @generation <= @generations
          progress = @generation.to_f / @generations
          solver.mutation_rate = interpolate(@rate_start, @rate_end, progress) if solver.mutation_rate
          if @probability_start and @probability_end
            solver.mutation_probability = interpolate(@probability_start, @probability_end, progress)
          end
        elsif @then_controller
          @then_controller.call(solver, best)
        end
      end

      # mutation rate to configure the solver with before the first generation
      def initial_rate
        @rate_start
      end

      private

        def interpolate(from, to, progress)
          from + (to - from) * progress
        end
    end

  end
end
