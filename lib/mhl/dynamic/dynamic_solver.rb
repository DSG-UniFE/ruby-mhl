require 'mhl/genetic_algorithm_solver'
require 'mhl/quantum_particle_swarm_optimization_solver'
require 'mhl/dynamic/integer_problem'
require 'mhl/dynamic/exploration'
require 'mhl/dynamic/solution_memory'
require 'mhl/dynamic/change_detector'

module MHL
  module Dynamic

    # Solves a sequence of related optimization problems over bounded integer
    # vectors (e.g., the placement of components in consecutive time slots,
    # each with its own workload) with either a GA or QPSO, reusing what was
    # learned in the previous problems.
    #
    # Strategies:
    #
    # * :restart    - every problem is solved from scratch (random initial
    #                 population), i.e., the "static" approach of re-running
    #                 the optimizer at every change.
    # * :warm_start - the initial population is seeded with the previous best
    #                 solution, some perturbations of it, the solutions
    #                 recalled from the (optional) explicit memory, and random
    #                 immigrants; the search is otherwise unchanged.
    # * :explore    - like :warm_start, but when a change of the objective is
    #                 detected (by re-evaluating the previous best solution)
    #                 the search starts with a strong exploration phase that
    #                 progressively turns into exploitation (hypermutation for
    #                 the GA, a decreasing contraction-expansion coefficient for
    #                 QPSO). When no change is detected, a reduced budget is
    #                 used.
    #
    # Fitness is maximized, according to the MHL convention.
    class DynamicSolver
      STRATEGIES = %i[restart warm_start explore].freeze
      ALGORITHMS = %i[ga qpso].freeze

      DEFAULT_EXPLORATION = {
        # GA: per-gene mutation rate right after a change (then decreasing to
        # the base mutation rate)
        rate_start: 0.15,
        # QPSO: contraction-expansion coefficient right after a change (then
        # decreasing to alpha_end)
        alpha_start: 1.1,
        alpha_end: 0.6,
        # length of the exploration phase, in generations/iterations
        generations: 25,
      }.freeze

      Result = Struct.new(:solution, :fitness, :changed, :change_magnitude,
                          :evaluations, :iterations, keyword_init: true)

      attr_reader :problem, :algorithm, :strategy, :best, :best_fitness, :history

      def initialize(problem:, algorithm: :ga, strategy: :explore,
                     population_size: 40, iterations: 100,
                     no_change_iterations: nil, elitism: 2,
                     mutation_rate: nil, alpha: 0.75,
                     seed_fraction: 0.5, perturbation_rate: 0.05,
                     memory: nil, memory_recall: 3,
                     change_tolerance: 1e-3, exploration: {},
                     random: Random.new, logger: nil)
        raise ArgumentError, "Unknown algorithm #{algorithm}" unless ALGORITHMS.include?(algorithm)
        raise ArgumentError, "Unknown strategy #{strategy}" unless STRATEGIES.include?(strategy)
        raise ArgumentError, 'Population size must be even' unless population_size.even?

        @problem = problem
        @algorithm = algorithm
        @strategy = strategy
        @population_size = population_size
        @iterations = iterations
        @no_change_iterations = no_change_iterations || iterations
        @elitism = elitism
        @mutation_rate = mutation_rate || [2.0 / problem.dimensions, 0.01].max
        @alpha = alpha
        @seed_fraction = seed_fraction
        @perturbation_rate = perturbation_rate
        @memory = memory
        @memory_recall = memory_recall
        @detector = ChangeDetector.new(tolerance: change_tolerance)
        @exploration = DEFAULT_EXPLORATION.merge(exploration)
        @random = random
        @logger = logger
        @history = []
      end

      # Sets the current best solution without running the solver, e.g., to
      # start from a solution of the first problem found by other means (when
      # fitness is nil, the next problem is always considered changed).
      def prime(solution, fitness: nil, environment: nil)
        @best = @problem.clamp(solution)
        @best_fitness = fitness
        @memory&.store(@best, fitness: fitness, environment: environment) if environment
        self
      end

      # Solves the current problem. func: callable(integer vector) -> fitness.
      # environment: optional numeric descriptor of the current environment
      # (used by the explicit memory). start: optional array of solutions to
      # seed the search with (e.g., heuristic solutions for the first problem).
      # concurrent, processes: how to evaluate func, as in the solve methods of
      # the solvers (processes: N evaluates in N child processes, concurrent:
      # true in multiple threads; see MHL::Evaluation).
      def optimize(func, environment: nil, start: [], concurrent: false, processes: nil)
        # change detection evaluates func in this process: count those
        # evaluations here, and the ones of the solver (which might happen in
        # child processes) with its evaluations counter
        evaluations = 0
        counted = lambda do |x|
          evaluations += 1
          func.call(x)
        end

        changed, magnitude = detect_change(counted)
        iterations = (changed || @strategy == :restart) ? @iterations : @no_change_iterations
        explore = (@strategy == :explore && changed && !@best.nil?)

        seeds = initial_seeds(environment, start)
        @logger&.info("DynamicSolver: strategy=#{@strategy} changed=#{changed} " \
                      "magnitude=#{magnitude.round(4)} seeds=#{seeds.size} iterations=#{iterations}")

        params = { concurrent: concurrent, processes: processes }
        solution, fitness, solver_evaluations =
          case @algorithm
          when :ga   then run_ga(func, seeds, iterations, explore, params)
          when :qpso then run_qpso(func, seeds, iterations, explore, params)
          end
        evaluations += solver_evaluations

        @best = solution
        @best_fitness = fitness
        @memory&.store(solution, fitness: fitness, environment: environment) if environment

        result = Result.new(solution: solution, fitness: fitness, changed: changed,
                            change_magnitude: magnitude, evaluations: evaluations,
                            iterations: iterations)
        @history << result
        result
      end

      private

        def detect_change(func)
          return [true, Float::INFINITY] if @best.nil? or @best_fitness.nil? or @strategy == :restart

          res = @detector.detect(func, [[@best, @best_fitness]])
          [res.changed?, res.magnitude]
        end

        def initial_seeds(environment, start)
          seeds = start.map {|s| @problem.clamp(s) }
          return seeds if @strategy == :restart or @best.nil?

          seeds << @best
          if @memory and environment and !@memory.empty?
            seeds.concat(@memory.recall(environment, @memory_recall))
          end
          seeds.uniq!

          # perturbations of the previous best fill up to seed_fraction of the
          # population; the rest is left to random immigrants
          n_seeded = (@population_size * @seed_fraction).round
          while seeds.size < n_seeded
            seeds << @problem.perturb(@best, @perturbation_rate, random: @random)
          end
          seeds.first(@population_size)
        end

        def run_ga(func, seeds, iterations, explore, params)
          controller = nil
          rate = @mutation_rate
          if explore
            controller = HypermutationController.new(rate_start: @exploration[:rate_start],
                                                     rate_end: @mutation_rate,
                                                     generations: @exploration[:generations])
            rate = controller.initial_rate
          end

          solver = MHL::GeneticAlgorithmSolver.new(
            population_size: @population_size,
            genotype_space_type: :integer,
            # with :reset mutations the mutation probability (i.e., the
            # inverse of the intensity of :delta mutations) is not used
            mutation_probability: 0.5,
            recombination_probability: 0.5,
            elitism: @elitism,
            controller: controller,
            genotype_space_conf: {
              dimensions: @problem.dimensions,
              constraints: @problem.ga_constraints,
              recombination_type: :uniform,
              mutation_type: :reset,
              mutation_rate: rate,
              random_func: -> { @problem.random_vector(random: @random) },
              start_population: seeds.empty? ? nil : seeds,
            },
            exit_condition: ->(gen, _best) { gen >= iterations },
            random: @random,
            quiet: true,
          )
          best = solver.solve(func, params)
          [best[:genotype].dup, best[:fitness], solver.evaluations]
        end

        def run_qpso(func, seeds, iterations, explore, params)
          alpha = if explore
            AlphaSchedule.new(alpha_start: @exploration[:alpha_start],
                              alpha_end: @exploration[:alpha_end],
                              iterations: @exploration[:generations])
          else
            @alpha
          end

          solver = MHL::QuantumPSOSolver.new(
            swarm_size: @population_size,
            constraints: @problem.pso_constraints,
            alpha: alpha,
            random_position_func: -> { @problem.to_position(@problem.random_vector(random: @random)).map {|x| x - 0.5 + @random.rand } },
            start_positions: seeds.empty? ? nil : seeds.map {|s| @problem.to_position(s) },
            exit_condition: ->(iter, _best) { iter >= iterations },
            random: @random,
            quiet: true,
          )
          best = solver.solve(->(pos) { func.call(@problem.from_position(pos)) }, params)
          [@problem.from_position(best[:position]), best[:height], solver.evaluations]
        end
    end

  end
end
